import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_query.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/paged_media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/get_media_use_case.dart';
import 'package:media_fast_view/features/media_library/domain/use_cases/update_directory_access_use_case.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/tag_model.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/assign_tag_use_case.dart';
import 'package:media_fast_view/features/media_library/presentation/view_models/media_grid_view_model.dart';
import 'package:media_fast_view/shared/providers/media_mutation_bus.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:path/path.dart' as p;
import 'package:media_fast_view/shared/utils/directory_id_utils.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/in_memory_isar_stores.dart';

import 'media_view_model_test.mocks.dart';

@GenerateMocks([IsarMediaDataSource, DirectoryRepository])
// ignore: unused_element
void _dummy() {}

class InMemoryMediaRepository implements MediaRepository {
  InMemoryMediaRepository(this._media);

  final List<MediaEntity> _media;

  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) async {
    if (tagIds.isEmpty) {
      return List<MediaEntity>.from(_media);
    }
    return _media.where((item) => item.tagIds.any(tagIds.contains)).toList();
  }

  @override
  Future<List<MediaEntity>> filterMediaByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) async {
    return (await filterMediaByTags(
      tagIds,
    )).where((item) => item.directoryId == directoryPath).toList();
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectory(String directoryId) async {
    return _media.where((item) => item.directoryId == directoryId).toList();
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    return getMediaForDirectory(directoryPath);
  }

  @override
  Future<List<MediaEntity>> getAllMedia() async {
    return List<MediaEntity>.from(_media);
  }

  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() async {
    final countsByDirectory = <String, DirectoryMediaCounts>{};

    for (final item in _media) {
      final previous =
          countsByDirectory[item.directoryId] ?? const DirectoryMediaCounts();
      countsByDirectory[item.directoryId] = DirectoryMediaCounts(
        totalMediaCount: previous.totalMediaCount + 1,
        taggedMediaCount:
            previous.taggedMediaCount + (item.tagIds.isNotEmpty ? 1 : 0),
      );
    }

    return countsByDirectory;
  }

  @override
  Future<MediaEntity?> getMediaById(String id) async {
    try {
      return _media.firstWhere((item) => item.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> removeMediaForDirectory(String directoryId) async {
    _media.removeWhere((item) => item.directoryId == directoryId);
  }

  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) async {
    final index = _media.indexWhere((item) => item.id == mediaId);
    if (index != -1) {
      _media[index] = _media[index].copyWith(tagIds: tagIds);
    }
  }

  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) async {
    final successfulIds = <String>[];
    for (final entry in mediaTags.entries) {
      final index = _media.indexWhere((item) => item.id == entry.key);
      if (index == -1) {
        continue;
      }
      _media[index] = _media[index].copyWith(tagIds: entry.value);
      successfulIds.add(entry.key);
    }
    return BatchUpdateResult(
      successfulIds: successfulIds,
      failureReasons: const <String, String>{},
    );
  }

  @override
  Future<void> removeMediaNotInDirectories(List<String> directoryIds) async {
    final allowedIds = directoryIds.toSet();
    _media.removeWhere((item) => !allowedIds.contains(item.directoryId));
  }

  /// No filesystem in this fake, so nothing can be confirmed missing.
  @override
  Future<int> pruneMissingMedia() async => 0;

  /// No filesystem in this fake, so there is nothing to re-read.
  @override
  Future<int> rescanLibrary({
    void Function(int done, int total)? onProgress,
  }) async => 0;

  @override
  Future<void> clearAllMedia() async {
    _media.clear();
  }

  @override
  Future<void> upsertMedia(List<MediaEntity> media) async {
    final mediaById = {for (final item in _media) item.id: item};
    for (final item in media) {
      mediaById[item.id] = item;
    }
    _media
      ..clear()
      ..addAll(mediaById.values);
  }
}

/// Bounded paged fake: global ordering before slicing, bounded page sizes,
/// bounded id resolution, and a counted repository-owned refresh.
class PagedInMemoryMediaRepository
    implements MediaRepository, PagedMediaRepository {
  PagedInMemoryMediaRepository(this._media);

  final List<MediaEntity> _media;
  int refreshCalls = 0;
  int resolveCalls = 0;
  final List<int> pageSizes = <int>[];
  final List<int> resolveBatchSizes = <int>[];
  int _generation = 0;

  List<MediaEntity> _scope(MediaQuery query) {
    Iterable<MediaEntity> items = _media;
    final target = query.targetDirectoryPath;
    if (target != null && target.isNotEmpty) {
      items = items.where((m) => p.equals(p.dirname(m.path), target));
    } else if (query.directoryIds.isNotEmpty) {
      items = items.where((m) => query.directoryIds.contains(m.directoryId));
    }
    final search = query.search?.trim().toLowerCase();
    if (search != null && search.isNotEmpty) {
      items = items.where(
        (m) =>
            m.name.toLowerCase().contains(search) ||
            m.path.toLowerCase().contains(search),
      );
    }
    if (query.onlyUntagged) {
      items = items.where((m) => m.tagIds.isEmpty);
    } else if (query.tagIds.isNotEmpty) {
      if (query.tagMatch == MediaTagMatch.all) {
        items = items.where(
          (m) => query.tagIds.every((t) => m.tagIds.contains(t)),
        );
      } else {
        items = items.where((m) => m.tagIds.any(query.tagIds.contains));
      }
    }
    final favs = query.favoriteIds;
    if (favs != null) {
      items = items.where((m) => favs.contains(m.id));
    } else if (query.onlyFavorites) {
      items = const <MediaEntity>[];
    }
    if (query.types.isNotEmpty) {
      items = items.where((m) => query.types.contains(m.type));
    }
    final sorted = items.toList();
    sorted.sort((a, b) {
      var result = 0;
      switch (query.sortField) {
        case MediaSortField.name:
          result = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          break;
        case MediaSortField.path:
          result = a.path.toLowerCase().compareTo(b.path.toLowerCase());
          break;
        case MediaSortField.lastModified:
          result = a.lastModified.compareTo(b.lastModified);
          break;
        case MediaSortField.size:
          result = a.size.compareTo(b.size);
          break;
      }
      if (result != 0) {
        return query.ascending ? result : -result;
      }
      return a.id.compareTo(b.id);
    });
    return sorted;
  }

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) async {
    pageSizes.add(query.pageSize);
    final ordered = _scope(query);
    final size = query.pageSize.clamp(1, MediaQuery.maxPageSize);
    final start = query.pageIndex * size;
    final items = start >= ordered.length
        ? const <MediaEntity>[]
        : ordered.sublist(start, (start + size).clamp(0, ordered.length));
    return MediaPage(
      items: List<MediaEntity>.unmodifiable(items),
      totalCount: ordered.length,
      pageIndex: query.pageIndex,
      pageSize: size,
      generation: _generation,
    );
  }

  @override
  Future<int> countMedia(MediaQuery query) async {
    return _scope(query).length;
  }

  @override
  Future<List<MediaEntity>> resolveMediaByIds(List<String> ids) async {
    resolveCalls++;
    resolveBatchSizes.add(ids.length);
    if (ids.length > PagedMediaRepository.maxResolvedIds) {
      throw ArgumentError('bounded to ${PagedMediaRepository.maxResolvedIds}');
    }
    final byId = {for (final m in _media) m.id: m};
    return <MediaEntity>[
      for (final id in ids.toSet())
        if (byId.containsKey(id)) byId[id]!,
    ];
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    refreshCalls++;
    return _media
        .where((m) => p.equals(p.dirname(m.path), directoryPath))
        .toList();
  }

  @override
  Future<List<MediaEntity>> getMediaForDirectory(String directoryId) async {
    return _media.where((m) => m.directoryId == directoryId).toList();
  }

  @override
  Future<List<MediaEntity>> getAllMedia() async =>
      List<MediaEntity>.from(_media);

  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() async =>
      const <String, DirectoryMediaCounts>{};

  @override
  Future<MediaEntity?> getMediaById(String id) async {
    try {
      return _media.firstWhere((m) => m.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) async {
    if (tagIds.isEmpty) {
      return List<MediaEntity>.from(_media);
    }
    return _media.where((m) => m.tagIds.any(tagIds.contains)).toList();
  }

  @override
  Future<List<MediaEntity>> filterMediaByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) async {
    refreshCalls++;
    final scoped = await getMediaForDirectoryPath(directoryPath);
    // getMediaForDirectoryPath already counted; keep one pass per call.
    refreshCalls--;
    if (tagIds.isEmpty) {
      return scoped;
    }
    return scoped.where((m) => m.tagIds.any(tagIds.contains)).toList();
  }

  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) async {
    final i = _media.indexWhere((m) => m.id == mediaId);
    if (i != -1) {
      _media[i] = _media[i].copyWith(tagIds: tagIds);
      _generation++;
    }
  }

  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) async {
    final ok = <String>[];
    for (final e in mediaTags.entries) {
      final i = _media.indexWhere((m) => m.id == e.key);
      if (i != -1) {
        _media[i] = _media[i].copyWith(tagIds: e.value);
        ok.add(e.key);
      }
    }
    if (ok.isNotEmpty) {
      _generation++;
    }
    return BatchUpdateResult(successfulIds: ok, failureReasons: const {});
  }

  @override
  Future<void> removeMediaForDirectory(String directoryId) async {
    _media.removeWhere((m) => m.directoryId == directoryId);
  }

  @override
  Future<void> removeMediaNotInDirectories(List<String> ids) async {
    final allowed = ids.toSet();
    _media.removeWhere((m) => !allowed.contains(m.directoryId));
  }

  @override
  Future<int> pruneMissingMedia() async => 0;

  @override
  Future<int> rescanLibrary({
    void Function(int done, int total)? onProgress,
  }) async => 0;

  @override
  Future<void> clearAllMedia() async {
    _media.clear();
  }

  @override
  Future<void> upsertMedia(List<MediaEntity> media) async {
    final byId = {for (final m in _media) m.id: m};
    for (final m in media) {
      byId[m.id] = m;
    }
    _media
      ..clear()
      ..addAll(byId.values);
  }
}

/// Simulates overlapping refreshes where the first completion is stale.
class PagedStaleMediaRepository extends PagedInMemoryMediaRepository {
  PagedStaleMediaRepository(super.media);

  var _calls = 0;

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    _calls++;
    if (_calls == 1) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return super.getMediaForDirectoryPath(directoryPath);
  }
}

/// Serves production-geometry pages (100/page) from a lazily computed
/// sequence: no materialized mirror, so the select-all work bound is
/// exercised at real page sizes without a 40k-row fixture.
class ArithmeticPagedRepository extends PagedInMemoryMediaRepository {
  ArithmeticPagedRepository(this.total) : super(const <MediaEntity>[]);

  final int total;

  /// Every served page size, in call order.
  final List<int> servedPageSizes = <int>[];

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) async {
    final size = query.pageSize.clamp(1, MediaQuery.maxPageSize);
    servedPageSizes.add(size);
    final start = query.pageIndex * size;
    final items = start >= total
        ? const <MediaEntity>[]
        : <MediaEntity>[
            for (var i = start; i < (start + size).clamp(0, total); i++)
              MediaEntity(
                id: 'a-${i.toString().padLeft(5, '0')}',
                path: '/dir1/a-${i.toString().padLeft(5, '0')}.jpg',
                name: 'a-${i.toString().padLeft(5, '0')}.jpg',
                type: MediaType.image,
                size: 100,
                lastModified: DateTime(2024, 1, 1),
                tagIds: const [],
                directoryId: generateDirectoryId('/dir1'),
              ),
          ];
    return MediaPage(
      items: List<MediaEntity>.unmodifiable(items),
      totalCount: total,
      pageIndex: query.pageIndex,
      pageSize: size,
      generation: _generation,
    );
  }
}

/// Fails page queries once armed, so loadMore/ensurePage/selectAll error
/// paths run against the real view model.
class FailingPagedRepository extends PagedInMemoryMediaRepository {
  FailingPagedRepository(super.media);

  bool armed = false;

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) async {
    if (armed && query.pageIndex > 0) {
      throw Exception('injected page failure');
    }
    return super.queryMediaPage(query);
  }
}

/// Gates the next page-0 fetch once so a filter change can land mid-walk.
class GateOncePagedRepository extends PagedInMemoryMediaRepository {
  GateOncePagedRepository(super.media);

  bool gateNextPageZero = false;
  Completer<MediaPage>? gate;
  MediaQuery? gatedQuery;
  final List<MediaQuery> seenQueries = <MediaQuery>[];

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) async {
    seenQueries.add(query);
    if (gateNextPageZero && query.pageIndex == 0) {
      gateNextPageZero = false;
      gate = Completer<MediaPage>();
      gatedQuery = query;
      return gate!.future;
    }
    return super.queryMediaPage(query);
  }
}

/// Marks every non-empty page truncated, like a capped evaluation window.
class TruncatingPagedRepository extends PagedInMemoryMediaRepository {
  TruncatingPagedRepository(super.media);

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) async {
    final page = await super.queryMediaPage(query);
    if (page.items.isEmpty) {
      return page;
    }
    return MediaPage(
      items: page.items,
      totalCount: page.totalCount,
      pageIndex: page.pageIndex,
      pageSize: page.pageSize,
      generation: page.generation,
      isTruncated: true,
    );
  }
}

/// Serves a fixed generation per page index to prove stale pages are dropped.
class PerPageGenerationRepository extends PagedInMemoryMediaRepository {
  PerPageGenerationRepository(super.media, this.generationByPage);

  final Map<int, int> generationByPage;

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) async {
    final page = await super.queryMediaPage(query);
    return MediaPage(
      items: page.items,
      totalCount: page.totalCount,
      pageIndex: page.pageIndex,
      pageSize: page.pageSize,
      generation: generationByPage[query.pageIndex] ?? page.generation,
    );
  }
}

/// Fails the next directory refresh once, then serves normally.
class FlakyRefreshRepository extends PagedInMemoryMediaRepository {
  FlakyRefreshRepository(super.media);

  bool failNextRefresh = false;

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    if (failNextRefresh) {
      failNextRefresh = false;
      throw Exception('injected refresh failure');
    }
    return super.getMediaForDirectoryPath(directoryPath);
  }
}

class InMemoryFavoritesRepository implements FavoritesRepository {
  final Map<String, FavoriteEntity> _favorites = <String, FavoriteEntity>{};

  String _key(String id, FavoriteItemType type) => '${type.name}::$id';

  @override
  Future<void> addFavorite(String mediaId) async {
    await addFavorites([
      FavoriteEntity(
        itemId: mediaId,
        itemType: FavoriteItemType.media,
        addedAt: DateTime.now(),
      ),
    ]);
  }

  @override
  Future<void> addFavorites(List<FavoriteEntity> favorites) async {
    for (final favorite in favorites) {
      _favorites[_key(favorite.itemId, favorite.itemType)] = favorite;
    }
  }

  @override
  Future<List<FavoriteEntity>> getFavorites() async {
    return _favorites.values.toList(growable: false);
  }

  @override
  Future<List<String>> getFavoriteMediaIds() async {
    return _favorites.values
        .where((fav) => fav.itemType == FavoriteItemType.media)
        .map((fav) => fav.itemId)
        .toList();
  }

  @override
  Future<bool> isFavorite(
    String itemId, {
    FavoriteItemType type = FavoriteItemType.media,
  }) async {
    return _favorites.containsKey(_key(itemId, type));
  }

  @override
  Future<void> removeFavorite(String itemId) async {
    await removeFavorites([itemId]);
  }

  @override
  Future<void> removeFavorites(List<String> itemIds) async {
    final ids = itemIds.toSet();
    _favorites.removeWhere((key, value) => ids.contains(value.itemId));
  }

  @override
  Future<List<String>> getFavoriteDirectoryIds() async {
    return _favorites.values
        .where((fav) => fav.itemType == FavoriteItemType.directory)
        .map((fav) => fav.itemId)
        .toList();
  }
}

// Mocks are now generated; remove inline Mock declarations

/// Polls [done] until it holds (10s budget, 5ms steps): a deterministic gate
/// for deferred/bus-driven effects, replacing fixed sleeps that are either
/// too short on slow CI or pure waste on fast runs. Fails loudly on timeout
/// instead of asserting against a half-settled state.
Future<void> _pollUntil(bool Function() done, {String? reason}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!done()) {
    if (!DateTime.now().isBefore(deadline)) {
      break;
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(
    done(),
    isTrue,
    reason: reason ?? 'timed out waiting for the expected state',
  );
}

/// Explicit split for provider vs VM-direct count traffic (no StackTrace).
abstract class _ProviderCountsHook {
  Future<Map<String, DirectoryMediaCounts>>
  getDirectoryMediaCountsForProvider();
}

/// P3 instrumented paged repository: counts directory-count aggregations
/// (the VM's eager work) and per-page fetches with real counts.
class P3CountingRepository extends PagedInMemoryMediaRepository
    implements _ProviderCountsHook {
  P3CountingRepository(super.media);

  /// VM-direct aggregations (via [_refreshDirectoryMediaCounts]).
  int directCountsCalls = 0;

  /// Provider-owned evaluations (via [directoryMediaCountsProvider],
  /// including invalidation ribbons). Tracked separately so the work-
  /// avoidance assertion (no VM-direct work without tagged sorts) is not
  /// conflated with badge-provider traffic. Incremented only through the
  /// explicit provider override in [p3container], never via StackTrace
  /// sniffing.
  int providerCountsCalls = 0;
  final Map<int, int> pageCallsByIndex = <int, int>{};

  Map<String, DirectoryMediaCounts> _computeCounts() {
    final counts = <String, DirectoryMediaCounts>{};
    for (final m in _media) {
      final prev = counts[m.directoryId] ?? const DirectoryMediaCounts();
      counts[m.directoryId] = DirectoryMediaCounts(
        totalMediaCount: prev.totalMediaCount + 1,
        taggedMediaCount: prev.taggedMediaCount + (m.tagIds.isNotEmpty ? 1 : 0),
      );
    }
    return counts;
  }

  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() async {
    directCountsCalls++;
    return _computeCounts();
  }

  @override
  Future<Map<String, DirectoryMediaCounts>>
  getDirectoryMediaCountsForProvider() async {
    providerCountsCalls++;
    return _computeCounts();
  }

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) async {
    pageCallsByIndex[query.pageIndex] =
        (pageCallsByIndex[query.pageIndex] ?? 0) + 1;
    return super.queryMediaPage(query);
  }
}

/// Adds an artificial delay to every page fetch so concurrent ensurePage
/// calls overlap in flight (coalescing test).
class P3DelayRepository extends PagedInMemoryMediaRepository
    implements _ProviderCountsHook {
  P3DelayRepository(super.media, {this.pageDelay = Duration.zero});

  Duration pageDelay;
  int directCountsCalls = 0;
  int providerCountsCalls = 0;
  final Map<int, int> pageCallsByIndex = <int, int>{};

  Map<String, DirectoryMediaCounts> _computeCounts() {
    final counts = <String, DirectoryMediaCounts>{};
    for (final m in _media) {
      final prev = counts[m.directoryId] ?? const DirectoryMediaCounts();
      counts[m.directoryId] = DirectoryMediaCounts(
        totalMediaCount: prev.totalMediaCount + 1,
        taggedMediaCount: prev.taggedMediaCount + (m.tagIds.isNotEmpty ? 1 : 0),
      );
    }
    return counts;
  }

  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() async {
    directCountsCalls++;
    return _computeCounts();
  }

  @override
  Future<Map<String, DirectoryMediaCounts>>
  getDirectoryMediaCountsForProvider() async {
    providerCountsCalls++;
    return _computeCounts();
  }

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) async {
    pageCallsByIndex[query.pageIndex] =
        (pageCallsByIndex[query.pageIndex] ?? 0) + 1;
    if (pageDelay != Duration.zero) {
      await Future<void>.delayed(pageDelay);
    }
    return super.queryMediaPage(query);
  }
}

/// Gates one page index once with a completer the test controls.
class P3GatePageRepository extends P3CountingRepository {
  P3GatePageRepository(super.media);

  int? gatedPage;
  Completer<MediaPage>? gate;
  MediaQuery? gatedQuery;

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) async {
    if (gatedPage != null && query.pageIndex == gatedPage && gate == null) {
      gate = Completer<MediaPage>();
      gatedQuery = query;
      // Count the parked call once.
      pageCallsByIndex[query.pageIndex] =
          (pageCallsByIndex[query.pageIndex] ?? 0) + 1;
      return gate!.future;
    }
    return super.queryMediaPage(query);
  }
}

/// Gates the next directory refresh once so a paged-to-tagged reload can be
/// superseded mid-flight.
class P3RefreshGateRepository extends P3CountingRepository {
  P3RefreshGateRepository(super.media);

  bool gateNextRefresh = false;
  Completer<List<MediaEntity>>? refreshGate;

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) async {
    if (gateNextRefresh) {
      gateNextRefresh = false;
      refreshGate = Completer<List<MediaEntity>>();
      return refreshGate!.future;
    }
    return super.getMediaForDirectoryPath(directoryPath);
  }
}

/// Throws [UnsupportedError] synchronously once armed, proving that
/// [MediaViewModel.ensurePage] maps even a synchronous fetch-creation throw
/// to a silent return (like the async error) instead of failing the future.
class _SyncThrowPageRepository extends PagedInMemoryMediaRepository {
  _SyncThrowPageRepository(super.media);

  bool syncThrow = false;

  @override
  Future<MediaPage> queryMediaPage(MediaQuery query) {
    if (syncThrow) {
      throw UnsupportedError('injected synchronous paged failure');
    }
    return super.queryMediaPage(query);
  }
}

ProviderContainer _createMediaTestContainer({
  required IsarMediaDataSource mediaDataSource,
  required InMemoryMediaRepository mediaRepository,
  required GetMediaUseCase getMediaUseCase,
  required InMemoryFavoritesRepository favoritesRepository,
  required UpdateDirectoryAccessUseCase updateDirectoryAccessUseCase,
}) {
  return ProviderContainer(
    overrides: [
      favoritesRepositoryProvider.overrideWith((ref) {
        return FavoritesRepositoryNotifier(favoritesRepository);
      }),
      mediaRepositoryProvider.overrideWith((ref) {
        return MediaRepositoryNotifier(mediaRepository);
      }),
      mediaViewModelProvider.overrideWithProvider((params) {
        return StateNotifierProvider.autoDispose<MediaViewModel, MediaState>(
          (ref) => MediaViewModel(
            ref,
            params,
            getMediaUseCase: getMediaUseCase,
            mediaDataSource: mediaDataSource,
            updateDirectoryAccessUseCase: updateDirectoryAccessUseCase,
          ),
        );
      }),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockIsarMediaDataSource mediaCache;
  late InMemoryMediaRepository mediaRepository;
  late InMemoryFavoritesRepository favoritesRepository;
  late GetMediaUseCase getMediaUseCase;
  late UpdateDirectoryAccessUseCase updateDirectoryAccessUseCase;
  late MockDirectoryRepository directoryRepository;
  const params = MediaViewModelParams(
    directoryPath: '/dir1',
    directoryName: 'Directory 1',
  );

  setUp(() async {
    // GridColumnsNotifier (read transitively by MediaViewModel) calls
    // SharedPreferences.getInstance() in its constructor; without this mock
    // the platform channel throws MissingPluginException and the provider
    // errors out (which auto-disposes and breaks every test using the VM).
    SharedPreferences.setMockInitialValues(<String, Object>{});
    mediaCache = MockIsarMediaDataSource();
    when(mediaCache.getMedia()).thenAnswer((_) async => <MediaModel>[]);
    when(
      mediaCache.getMediaForDirectory(any),
    ).thenAnswer((_) async => <MediaModel>[]);
    when(mediaCache.removeMediaForDirectory(any)).thenAnswer((_) async {});
    when(mediaCache.upsertMedia(any)).thenAnswer((_) async {});
    favoritesRepository = InMemoryFavoritesRepository();
    directoryRepository = MockDirectoryRepository();
    when(
      directoryRepository.updateDirectoryMetadata(
        any,
        path: anyNamed('path'),
        name: anyNamed('name'),
        bookmarkData: anyNamed('bookmarkData'),
      ),
    ).thenAnswer((_) async {});
    updateDirectoryAccessUseCase = UpdateDirectoryAccessUseCase(
      directoryRepository,
    );
    mediaRepository = InMemoryMediaRepository([
      MediaEntity(
        id: 'm1',
        path: '/dir1/media1.jpg',
        name: 'media1.jpg',
        type: MediaType.image,
        size: 1000,
        lastModified: DateTime(2024, 1, 1),
        tagIds: const ['shared', 'blue'],
        directoryId: '/dir1',
      ),
      MediaEntity(
        id: 'm2',
        path: '/dir1/media2.jpg',
        name: 'media2.jpg',
        type: MediaType.image,
        size: 2000,
        lastModified: DateTime(2024, 1, 2),
        tagIds: const ['shared', 'green'],
        directoryId: '/dir1',
      ),
      MediaEntity(
        id: 'm3',
        path: '/dir1/media3.jpg',
        name: 'media3.jpg',
        type: MediaType.image,
        size: 3000,
        lastModified: DateTime(2024, 1, 3),
        tagIds: const ['other'],
        directoryId: '/dir1',
      ),
    ]);
    getMediaUseCase = GetMediaUseCase(mediaRepository);
  });

  test(
    'loadMedia retains tags via repository-owned persistence only',
    () async {
      final container = _createMediaTestContainer(
        mediaDataSource: mediaCache,
        mediaRepository: mediaRepository,
        getMediaUseCase: getMediaUseCase,
        favoritesRepository: favoritesRepository,
        updateDirectoryAccessUseCase: updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );

      final viewModel = container.read(mediaViewModelProvider(params).notifier);
      await viewModel.loadMedia();
      clearInteractions(mediaCache);

      await viewModel.loadMedia();

      // Refresh ownership: the VM performs no direct cache reads/deletes/
      // upserts. Persistence lives in the single repository-owned pass, so
      // the VM leaves the data source alone and tags survive as persisted
      // outcomes rather than VM-cache interactions.
      verifyNever(mediaCache.getMediaForDirectory(any));
      verifyNever(mediaCache.getMedia());
      verifyNever(mediaCache.removeMediaForDirectory(any));
      verifyNever(mediaCache.upsertMedia(any));

      final state = container.read(mediaViewModelProvider(params));
      expect(state, isA<MediaLoaded>());
      final loaded = state as MediaLoaded;
      final byId = {for (final m in loaded.media) m.id: m};
      expect(byId['m1']!.tagIds, containsAll(<String>['shared', 'blue']));
      expect(byId['m2']!.tagIds, containsAll(<String>['shared', 'green']));
    },
  );

  test('toggleMediaSelection toggles selection state', () async {
    final container = _createMediaTestContainer(
      mediaDataSource: mediaCache,
      mediaRepository: mediaRepository,
      getMediaUseCase: getMediaUseCase,
      favoritesRepository: favoritesRepository,
      updateDirectoryAccessUseCase: updateDirectoryAccessUseCase,
    );
    addTearDown(container.dispose);
    addTearDown(
      container.listen(mediaViewModelProvider(params), (_, __) {}).close,
    );

    final viewModel = container.read(mediaViewModelProvider(params).notifier);
    await viewModel.loadMedia();

    viewModel.toggleMediaSelection('m1');

    final state = container.read(mediaViewModelProvider(params));
    expect(state, isA<MediaLoaded>());
    final loaded = state as MediaLoaded;
    expect(loaded.selectedMediaIds, {'m1'});
    expect(loaded.isSelectionMode, isTrue);

    viewModel.toggleMediaSelection('m1');
    final cleared =
        container.read(mediaViewModelProvider(params)) as MediaLoaded;
    expect(cleared.selectedMediaIds, isEmpty);
    // Production keeps `isSelectionMode` true after the last item is
    // deselected — only `clearMediaSelection()` exits selection mode.
    expect(cleared.isSelectionMode, isTrue);
  });

  test('selectMediaRange appends when requested', () async {
    final container = _createMediaTestContainer(
      mediaDataSource: mediaCache,
      mediaRepository: mediaRepository,
      getMediaUseCase: getMediaUseCase,
      favoritesRepository: favoritesRepository,
      updateDirectoryAccessUseCase: updateDirectoryAccessUseCase,
    );
    addTearDown(container.dispose);
    addTearDown(
      container.listen(mediaViewModelProvider(params), (_, __) {}).close,
    );

    final viewModel = container.read(mediaViewModelProvider(params).notifier);
    await viewModel.loadMedia();

    viewModel.selectMediaRange(const ['m1', 'm2']);
    MediaLoaded state =
        container.read(mediaViewModelProvider(params)) as MediaLoaded;
    expect(state.selectedMediaIds, {'m1', 'm2'});
    expect(state.isSelectionMode, isTrue);

    viewModel.selectMediaRange(const ['m3'], append: true);
    state = container.read(mediaViewModelProvider(params)) as MediaLoaded;
    expect(state.selectedMediaIds, {'m1', 'm2', 'm3'});
  });

  test('clearMediaSelection resets selection providers', () async {
    final container = _createMediaTestContainer(
      mediaDataSource: mediaCache,
      mediaRepository: mediaRepository,
      getMediaUseCase: getMediaUseCase,
      favoritesRepository: favoritesRepository,
      updateDirectoryAccessUseCase: updateDirectoryAccessUseCase,
    );
    addTearDown(container.dispose);
    addTearDown(
      container.listen(mediaViewModelProvider(params), (_, __) {}).close,
    );

    final viewModel = container.read(mediaViewModelProvider(params).notifier);
    await viewModel.loadMedia();
    viewModel.selectMediaRange(const ['m1', 'm2']);

    viewModel.clearMediaSelection();

    final state = container.read(mediaViewModelProvider(params)) as MediaLoaded;
    expect(state.selectedMediaIds, isEmpty);
    expect(state.isSelectionMode, isFalse);
    expect(container.read(selectedMediaIdsProvider(params)), isEmpty);
    expect(container.read(mediaSelectionModeProvider(params)), isFalse);
    expect(container.read(selectedMediaCountProvider(params)), 0);
  });

  test('commonTagIdsForSelection returns shared tags', () async {
    final container = _createMediaTestContainer(
      mediaDataSource: mediaCache,
      mediaRepository: mediaRepository,
      getMediaUseCase: getMediaUseCase,
      favoritesRepository: favoritesRepository,
      updateDirectoryAccessUseCase: updateDirectoryAccessUseCase,
    );
    addTearDown(container.dispose);
    addTearDown(
      container.listen(mediaViewModelProvider(params), (_, __) {}).close,
    );

    final viewModel = container.read(mediaViewModelProvider(params).notifier);
    await viewModel.loadMedia();
    viewModel.selectMediaRange(const ['m1', 'm2']);

    expect(viewModel.commonTagIdsForSelection(), ['shared']);
  });

  test(
    'changeSortOption sorts subdirectories by tagged percentage in both directions',
    () async {
      const childAlphaPath = '/dir1/alpha';
      const childBetaPath = '/dir1/beta';
      const childEmptyPath = '/dir1/empty';

      mediaRepository = InMemoryMediaRepository([
        MediaEntity(
          id: 'dir-alpha',
          path: childAlphaPath,
          name: 'Alpha',
          type: MediaType.directory,
          size: 0,
          lastModified: DateTime(2024, 1, 1),
          tagIds: const [],
          directoryId: '/dir1',
        ),
        MediaEntity(
          id: 'dir-beta',
          path: childBetaPath,
          name: 'Beta',
          type: MediaType.directory,
          size: 0,
          lastModified: DateTime(2024, 1, 2),
          tagIds: const [],
          directoryId: '/dir1',
        ),
        MediaEntity(
          id: 'dir-empty',
          path: childEmptyPath,
          name: 'Empty',
          type: MediaType.directory,
          size: 0,
          lastModified: DateTime(2024, 1, 3),
          tagIds: const [],
          directoryId: '/dir1',
        ),
        MediaEntity(
          id: 'file-1',
          path: '/dir1/file-1.jpg',
          name: 'file-1.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: DateTime(2024, 1, 4),
          tagIds: const ['local'],
          directoryId: '/dir1',
        ),
        MediaEntity(
          id: 'alpha-1',
          path: '$childAlphaPath/1.jpg',
          name: '1.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: DateTime(2024, 1, 5),
          tagIds: const ['tag-a'],
          directoryId: generateDirectoryId(childAlphaPath),
        ),
        MediaEntity(
          id: 'alpha-2',
          path: '$childAlphaPath/2.jpg',
          name: '2.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: DateTime(2024, 1, 5),
          tagIds: const <String>[],
          directoryId: generateDirectoryId(childAlphaPath),
        ),
        MediaEntity(
          id: 'beta-1',
          path: '$childBetaPath/1.jpg',
          name: '1.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: DateTime(2024, 1, 5),
          tagIds: const ['tag-b'],
          directoryId: generateDirectoryId(childBetaPath),
        ),
      ]);
      getMediaUseCase = GetMediaUseCase(mediaRepository);

      final container = _createMediaTestContainer(
        mediaDataSource: mediaCache,
        mediaRepository: mediaRepository,
        getMediaUseCase: getMediaUseCase,
        favoritesRepository: favoritesRepository,
        updateDirectoryAccessUseCase: updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );

      final viewModel = container.read(mediaViewModelProvider(params).notifier);
      await viewModel.loadMedia();

      viewModel.changeSortOption(MediaSortOption.taggedPercentageDescending);

      final descendingState =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(descendingState.media.map((media) => media.name).toList(), [
        'Beta',
        'Alpha',
        'Empty',
        'file-1.jpg',
      ]);
      expect(
        descendingState.sortOption,
        MediaSortOption.taggedPercentageDescending,
      );

      viewModel.changeSortOption(MediaSortOption.taggedPercentageAscending);

      final ascendingState =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(ascendingState.media.map((media) => media.name).toList(), [
        'Empty',
        'Alpha',
        'Beta',
        'file-1.jpg',
      ]);
      expect(
        ascendingState.sortOption,
        MediaSortOption.taggedPercentageAscending,
      );
    },
  );

  group('applyMutation', () {
    /// The grid under test, already loaded with m1, m2, m3 from /dir1.
    Future<
      ({
        ProviderContainer container,
        MediaViewModel viewModel,
        List<MediaState> states,
      })
    >
    loadedGrid() async {
      final container = _createMediaTestContainer(
        mediaDataSource: mediaCache,
        mediaRepository: mediaRepository,
        getMediaUseCase: getMediaUseCase,
        favoritesRepository: favoritesRepository,
        updateDirectoryAccessUseCase: updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );

      final viewModel = container.read(mediaViewModelProvider(params).notifier);
      await viewModel.loadMedia();

      // Recorded only from here on, so the load's own MediaLoading is excluded.
      final states = <MediaState>[];
      final statesSubscription = container.listen<MediaState>(
        mediaViewModelProvider(params),
        (_, next) => states.add(next),
      );
      addTearDown(statesSubscription.close);
      return (container: container, viewModel: viewModel, states: states);
    }

    MediaEntity entity(
      String id,
      String path, {
      MediaType type = MediaType.image,
    }) {
      return MediaEntity(
        id: id,
        path: path,
        name: p.basename(path),
        type: type,
        size: 1,
        lastModified: DateTime(2024, 1, 1),
        tagIds: const [],
        directoryId: '/dir1',
      );
    }

    List<String> idsOf(MediaState state) =>
        (state as MediaLoaded).media.map((m) => m.id).toList();

    test('a delete drops the tile without ever showing a spinner', () async {
      final grid = await loadedGrid();

      await grid.viewModel.applyMutation(
        MediaMutation(
          sequence: 1,
          kind: MediaMutationKind.deleted,
          removed: [entity('m2', '/dir1/media2.jpg')],
        ),
      );

      expect(idsOf(grid.states.last), ['m1', 'm3']);
      // The whole point of the change: no reload.
      expect(grid.states.whereType<MediaLoading>(), isEmpty);
    });

    test('an active search survives the mutation', () async {
      final grid = await loadedGrid();
      grid.viewModel.searchMedia('media');

      await grid.viewModel.applyMutation(
        MediaMutation(
          sequence: 1,
          kind: MediaMutationKind.deleted,
          removed: [entity('m2', '/dir1/media2.jpg')],
        ),
      );

      // A rescan used to reset the query to '' — the filter would silently drop.
      expect((grid.states.last as MediaLoaded).searchQuery, 'media');
      expect(idsOf(grid.states.last), ['m1', 'm3']);
    });

    test('a removal matches on path even when the ids differ', () async {
      final grid = await loadedGrid();

      // A folder tile scanned into the grid and the same folder described by the
      // screen it belongs to can carry differently-derived ids.
      await grid.viewModel.applyMutation(
        MediaMutation(
          sequence: 1,
          kind: MediaMutationKind.deleted,
          removed: [entity('a-completely-different-id', '/dir1/media2.jpg')],
        ),
      );

      expect(idsOf(grid.states.last), ['m1', 'm3']);
    });

    test('removing a folder also drops everything cached under it', () async {
      final grid = await loadedGrid();

      await grid.viewModel.applyMutation(
        MediaMutation(
          sequence: 1,
          kind: MediaMutationKind.deleted,
          removed: [entity('d', '/dir1', type: MediaType.directory)],
        ),
      );

      expect(grid.states.last, isA<MediaEmpty>());
    });

    test(
      'emptying the grid lands on the empty state, and an add revives it',
      () async {
        final grid = await loadedGrid();

        await grid.viewModel.applyMutation(
          MediaMutation(
            sequence: 1,
            kind: MediaMutationKind.deleted,
            removed: [
              entity('m1', '/dir1/media1.jpg'),
              entity('m2', '/dir1/media2.jpg'),
              entity('m3', '/dir1/media3.jpg'),
            ],
          ),
        );
        expect(grid.states.last, isA<MediaEmpty>());

        await grid.viewModel.applyMutation(
          MediaMutation(
            sequence: 2,
            kind: MediaMutationKind.copied,
            added: [entity('new', '/dir1/new.jpg')],
          ),
        );

        expect(grid.states.last, isA<MediaLoaded>());
        expect(idsOf(grid.states.last), ['new']);
      },
    );

    test('an item added to another folder is ignored', () async {
      final grid = await loadedGrid();

      await grid.viewModel.applyMutation(
        MediaMutation(
          sequence: 1,
          kind: MediaMutationKind.copied,
          added: [entity('elsewhere', '/other/copy.jpg')],
        ),
      );

      // The common case for a copy: it landed somewhere this grid doesn't show.
      expect(grid.states, isEmpty);
    });

    test('an item added to this folder appears, in sort order', () async {
      final grid = await loadedGrid();

      await grid.viewModel.applyMutation(
        MediaMutation(
          sequence: 1,
          kind: MediaMutationKind.copied,
          added: [entity('aa', '/dir1/aaa.jpg')],
        ),
      );

      expect(idsOf(grid.states.last), ['aa', 'm1', 'm2', 'm3']);
    });

    test('re-applying the same mutation changes nothing', () async {
      final grid = await loadedGrid();
      final mutation = MediaMutation(
        sequence: 1,
        kind: MediaMutationKind.deleted,
        removed: [entity('m2', '/dir1/media2.jpg')],
      );

      await grid.viewModel.applyMutation(mutation);
      final afterFirst = grid.states.length;
      await grid.viewModel.applyMutation(mutation);

      expect(grid.states.length, afterFirst);
      expect(idsOf(grid.states.last), ['m1', 'm3']);
    });

    test('a removed item is pruned from the selection', () async {
      final grid = await loadedGrid();
      grid.viewModel.toggleMediaSelection('m1');
      grid.viewModel.toggleMediaSelection('m2');

      await grid.viewModel.applyMutation(
        MediaMutation(
          sequence: 1,
          kind: MediaMutationKind.deleted,
          removed: [entity('m2', '/dir1/media2.jpg')],
        ),
      );

      // m1 stays selected — a partially failed batch can be retried from it.
      expect(grid.viewModel.selectedMediaIds, {'m1'});
      expect(grid.viewModel.isSelectionMode, isTrue);

      await grid.viewModel.applyMutation(
        MediaMutation(
          sequence: 2,
          kind: MediaMutationKind.deleted,
          removed: [entity('m1', '/dir1/media1.jpg')],
        ),
      );

      expect(grid.viewModel.selectedMediaIds, isEmpty);
      expect(grid.viewModel.isSelectionMode, isFalse);
    });

    test('a grid created after a mutation does not replay it', () async {
      final container = _createMediaTestContainer(
        mediaDataSource: mediaCache,
        mediaRepository: mediaRepository,
        getMediaUseCase: getMediaUseCase,
        favoritesRepository: favoritesRepository,
        updateDirectoryAccessUseCase: updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);

      container.read(mediaMutationBusProvider.notifier).publishDeleted([
        entity('m2', '/dir1/media2.jpg'),
      ]);

      // The bus keeps its last mutation. A grid built afterwards has already
      // scanned the truth, so replaying it would drop a tile twice.
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final viewModel = container.read(mediaViewModelProvider(params).notifier);
      await viewModel.loadMedia();

      final state = container.read(mediaViewModelProvider(params));
      expect((state as MediaLoaded).media.map((m) => m.id), ['m1', 'm2', 'm3']);
    });
  });

  group('bounded paged grid', () {
    PagedInMemoryMediaRepository pagedRepo(List<MediaEntity> media) {
      return PagedInMemoryMediaRepository(media);
    }

    ProviderContainer pagedContainer(
      PagedInMemoryMediaRepository repo,
      MockIsarMediaDataSource cache,
      InMemoryFavoritesRepository favs,
      UpdateDirectoryAccessUseCase updateUseCase, {
      AssignTagUseCase? assignTagUseCase,
    }) {
      final useCase = GetMediaUseCase(repo);
      return ProviderContainer(
        overrides: [
          favoritesRepositoryProvider.overrideWith((ref) {
            return FavoritesRepositoryNotifier(favs);
          }),
          mediaRepositoryProvider.overrideWith((ref) {
            return MediaRepositoryNotifier(repo);
          }),
          if (assignTagUseCase != null)
            assignTagUseCaseProvider.overrideWith((ref) => assignTagUseCase),
          mediaViewModelProvider.overrideWithProvider((params) {
            return StateNotifierProvider.autoDispose<
              MediaViewModel,
              MediaState
            >(
              (ref) => MediaViewModel(
                ref,
                params,
                getMediaUseCase: useCase,
                mediaDataSource: cache,
                updateDirectoryAccessUseCase: updateUseCase,
              ),
            );
          }),
        ],
      );
    }

    MediaEntity pagedEntity(
      String id,
      String dir, {
      List<String> tags = const [],
    }) {
      return MediaEntity(
        id: id,
        path: '$dir/$id.jpg',
        name: '$id.jpg',
        type: MediaType.image,
        size: 100,
        lastModified: DateTime(2024, 1, 1),
        tagIds: tags,
        directoryId: generateDirectoryId(dir),
      );
    }

    test('exact cross-page sorting is global, not per-page', () async {
      // Names chosen so per-page sorting would differ from global sorting
      // when sliced naively; the repository must order globally first.
      final media = <MediaEntity>[
        for (var i = 0; i < 250; i++)
          pagedEntity('m-${(250 - i).toString().padLeft(3, '0')}', '/dir1'),
      ];
      final repo = pagedRepo(media);
      final container = pagedContainer(
        repo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();

      // First window is the globally smallest page.
      var state = container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(state.totalCount, 250);
      expect(state.media.length, MediaViewModel.gridPageSize);
      expect(state.media.first.name, 'm-001.jpg');

      // Walk the whole result via bounded pages; every window is appended as
      // it loads and the full concatenation must equal the globally sorted
      // order (not just the tail window after eviction).
      final seenIds = <String>{};
      final concatenated = <String>[];
      void appendWindow(List<MediaEntity> window) {
        for (final item in window) {
          if (seenIds.add(item.id)) {
            concatenated.add(item.id);
          }
        }
      }

      appendWindow(state.media);
      while (vm.hasMore) {
        await vm.loadMore();
        state = container.read(mediaViewModelProvider(params)) as MediaLoaded;
        appendWindow(state.media);
        // Resident stays bounded while the whole result is reachable.
        expect(
          vm.residentCount,
          lessThanOrEqualTo(
            MediaViewModel.gridPageSize * MediaViewModel.maxResidentPages,
          ),
        );
      }
      // After eviction the tail window holds the globally largest ids.
      expect(state.media.last.name, 'm-250.jpg');
      // Full concatenation across the walk equals the globally sorted order.
      expect(concatenated, <String>[
        for (var i = 1; i <= 250; i++) 'm-${i.toString().padLeft(3, '0')}',
      ]);
      // Page fetches were bounded.
      for (final call in repo.pageSizes) {
        expect(call, lessThanOrEqualTo(MediaQuery.maxPageSize));
      }
      expect(concatenated.first, 'm-001');
    });

    test('resident entities stay bounded with eviction', () async {
      final media = <MediaEntity>[
        for (var i = 0; i < 500; i++) pagedEntity('e-$i', '/dir1'),
      ];
      final repo = pagedRepo(media);
      final container = pagedContainer(
        repo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();
      expect(vm.totalCount, 500);
      expect(vm.residentCount, MediaViewModel.gridPageSize);

      await vm.ensurePage(4);
      expect(
        vm.residentCount,
        lessThanOrEqualTo(
          MediaViewModel.gridPageSize * MediaViewModel.maxResidentPages,
        ),
      );
      // Whole result still known while residence is bounded.
      final state =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(state.totalCount, 500);
      expect(
        state.media.length,
        lessThanOrEqualTo(
          MediaViewModel.gridPageSize * MediaViewModel.maxResidentPages,
        ),
      );
    });

    test('eviction follows LRU order with re-touch recency', () async {
      // Zero-padded names pin page boundaries: page k holds
      // l-(100k)..l-(100k+99), so victim identity is observable through the
      // resident window instead of an internal LRU list.
      final media = <MediaEntity>[
        for (var i = 0; i < 500; i++)
          pagedEntity('l-${i.toString().padLeft(3, '0')}', '/dir1'),
      ];
      final repo = pagedRepo(media);
      final container = pagedContainer(
        repo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();

      Set<String> residentIds() =>
          (container.read(mediaViewModelProvider(params)) as MediaLoaded).media
              .map((m) => m.id)
              .toSet();

      await vm.ensurePage(1);
      await vm.ensurePage(2);
      await vm.ensurePage(3);
      // Four pages touched, three resident: page 0 (oldest untouched) is
      // the victim.
      expect(vm.residentCount, 3 * MediaViewModel.gridPageSize);
      var ids = residentIds();
      expect(ids, hasLength(3 * MediaViewModel.gridPageSize));
      expect(ids.contains('l-000'), isFalse);
      expect(ids.contains('l-100'), isTrue);
      expect(ids.contains('l-399'), isTrue);

      // Re-touch page 1, then fetch page 4: the victim is page 2 (oldest
      // untouched), not the re-touched page 1.
      await vm.ensurePage(1);
      await vm.ensurePage(4);
      expect(vm.residentCount, 3 * MediaViewModel.gridPageSize);
      ids = residentIds();
      expect(ids.contains('l-100'), isTrue);
      expect(ids.contains('l-200'), isFalse);
      expect(ids.contains('l-300'), isTrue);
      expect(ids.contains('l-400'), isTrue);
      // Whole result still known while residence is bounded.
      expect(vm.totalCount, 500);
    });

    test(
      'range selection spanning evicted pages resolves in bounded chunks',
      () async {
        // 600 rows with alternating tags; zero-padded names pin page k to
        // g-(100k)..g-(100k+99).
        final media = <MediaEntity>[
          for (var i = 0; i < 600; i++)
            pagedEntity(
              'g-${i.toString().padLeft(3, '0')}',
              '/dir1',
              tags: <String>[if (i.isEven) 'even' else 'odd'],
            ),
        ];
        final repo = pagedRepo(media);
        final container = pagedContainer(
          repo,
          mediaCache,
          favoritesRepository,
          updateDirectoryAccessUseCase,
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );
        final vm = container.read(mediaViewModelProvider(params).notifier);
        await vm.loadMedia();

        // Range-select the whole result in two appends, then toggle one id off
        // and back on.
        vm.selectMediaRange(<String>[
          for (var i = 0; i < 300; i++) 'g-${i.toString().padLeft(3, '0')}',
        ]);
        vm.selectMediaRange(<String>[
          for (var i = 300; i < 600; i++) 'g-${i.toString().padLeft(3, '0')}',
        ], append: true);
        expect(vm.selectedMediaCount, 600);
        vm.toggleMediaSelection('g-000');
        expect(vm.selectedMediaCount, 599);
        vm.toggleMediaSelection('g-000');
        expect(vm.selectedMediaCount, 600);

        // Evict pages 0..2; only pages 3..5 stay resident.
        for (var page = 1; page <= 5; page++) {
          await vm.ensurePage(page);
        }
        // Eviction never clears the selection.
        expect(vm.selectedMediaCount, 600);

        // The tag union spans evicted pages, so resolution walks the missing
        // ids in bounded chunks.
        final union = await vm.tagIdsInSelectionAsync();
        expect(union.toSet(), <String>{'even', 'odd'});
        expect(repo.resolveCalls, 2);
        expect(repo.resolveBatchSizes, <int>[256, 44]);
        for (final batch in repo.resolveBatchSizes) {
          expect(batch, lessThanOrEqualTo(PagedMediaRepository.maxResolvedIds));
        }
      },
    );

    test('selection survives eviction', () async {
      final media = <MediaEntity>[
        for (var i = 0; i < 350; i++) pagedEntity('s-$i', '/dir1'),
      ];
      final repo = pagedRepo(media);
      final container = pagedContainer(
        repo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();
      await vm.selectAll();
      expect(vm.selectedMediaCount, 350);

      // Evict the pages holding the first selections.
      await vm.ensurePage(3);
      expect(vm.selectedMediaCount, 350);
      final state =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(state.selectedMediaIds.length, 350);

      // Bulk tag union still resolves whole-result via bounded lookups.
      final union = await vm.tagIdsInSelectionAsync();
      expect(union, isEmpty);
      expect(repo.resolveCalls, greaterThan(0));
      for (final batch in repo.resolveBatchSizes) {
        expect(batch, lessThanOrEqualTo(PagedMediaRepository.maxResolvedIds));
      }
    });

    test('stale refresh completion is rejected', () async {
      final media = <MediaEntity>[
        pagedEntity('apple', '/dir1'),
        pagedEntity('banana', '/dir1'),
      ];
      final repo = PagedStaleMediaRepository(media);
      final container = pagedContainer(
        repo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);

      final first = vm.loadMedia();
      // Second refresh supersedes the first before it completes.
      final second = vm.loadMedia();
      await Future.wait([first, second]);

      final state = container.read(mediaViewModelProvider(params));
      expect(state, isA<MediaLoaded>());
      // Only the live generation emits; no error or torn window.
      expect((state as MediaLoaded).totalCount, 2);
    });

    test(
      'disposing mid-load drops the late fetch without a stale publish',
      () async {
        final media = <MediaEntity>[
          pagedEntity('d-1', '/dir1'),
          pagedEntity('d-2', '/dir1'),
        ];
        final repo = GateOncePagedRepository(media);
        final container = pagedContainer(
          repo,
          mediaCache,
          favoritesRepository,
          updateDirectoryAccessUseCase,
        );
        addTearDown(container.dispose);
        final keepAlive = container.listen(
          mediaViewModelProvider(params),
          (_, __) {},
        );
        addTearDown(keepAlive.close);

        // Gate the constructor auto-load's page-0 fetch before the VM exists.
        repo.gateNextPageZero = true;
        final vm = container.read(mediaViewModelProvider(params).notifier);
        // Wait until the load is parked inside the gated page-0 fetch ...
        await _pollUntil(
          () => repo.gate != null,
          reason: 'auto-load never reached the gated page-0 fetch',
        );
        // ... then dispose the grid: dropping the last listener auto-disposes
        // the provider mid-load (one of ~30 dispose guards in the VM).
        keepAlive.close();
        await container.pump();
        // While the old grid is dead, the library changes underneath it.
        media.add(pagedEntity('d-3', '/dir1'));

        // The parked fetch completes late, against a dead grid. The
        // mounted/request guards must drop it: no state assignment on a
        // disposed notifier (which would throw), no unhandled async error.
        final shadow = PagedInMemoryMediaRepository(media);
        repo.gate!.complete(await shadow.queryMediaPage(repo.gatedQuery!));
        await container.pump();

        // The provider was disposed and recreates fresh on next read ...
        final fresh = container.read(mediaViewModelProvider(params).notifier);
        expect(identical(fresh, vm), isFalse);
        // Hold the fresh grid alive: without a listener every poll-loop read
        // below would recreate the auto-disposed provider and restart its
        // auto-load instead of observing one load settle.
        final freshKeepAlive = container.listen(
          mediaViewModelProvider(params),
          (_, __) {},
        );
        addTearDown(freshKeepAlive.close);
        // ... and the fresh grid loads current truth, never the parked
        // snapshot: the row added while the old grid was dead is visible.
        await _pollUntil(
          () => container.read(mediaViewModelProvider(params)) is MediaLoaded,
          reason: 'fresh grid never loaded after the mid-load dispose',
        );
        final reloaded =
            container.read(mediaViewModelProvider(params)) as MediaLoaded;
        expect(reloaded.totalCount, 3);
        expect(reloaded.media.map((m) => m.id), contains('d-3'));
      },
    );

    test('selection-only updates retain the resident list identity', () async {
      // Mirrors the directory-side projection-identity pattern: selection
      // changes must not rebuild the tile list.
      final media = <MediaEntity>[
        pagedEntity('i-1', '/dir1'),
        pagedEntity('i-2', '/dir1'),
        pagedEntity('i-3', '/dir1'),
      ];
      final repo = pagedRepo(media);
      final container = pagedContainer(
        repo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();
      final before =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;

      vm.toggleMediaSelection('i-1');
      final selected =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(selected.selectedMediaIds, {'i-1'});
      expect(identical(before.media, selected.media), isTrue);

      vm.selectMediaRange(const ['i-1', 'i-2']);
      final ranged =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(ranged.selectedMediaIds, {'i-1', 'i-2'});
      expect(identical(selected.media, ranged.media), isTrue);

      vm.clearMediaSelection();
      final cleared =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(cleared.selectedMediaIds, isEmpty);
      expect(identical(ranged.media, cleared.media), isTrue);
    });

    test(
      'select()-based slices stay quiet across unrelated window changes',
      () async {
        final media = <MediaEntity>[
          for (var i = 0; i < 250; i++)
            pagedEntity('v-${i.toString().padLeft(3, '0')}', '/dir1'),
        ];
        final repo = pagedRepo(media);
        final container = pagedContainer(
          repo,
          mediaCache,
          favoritesRepository,
          updateDirectoryAccessUseCase,
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );
        final vm = container.read(mediaViewModelProvider(params).notifier);
        await vm.loadMedia();

        var sortEmits = 0;
        var countEmits = 0;
        final sortSubscription = container.listen<MediaSortOption>(
          mediaGridSortProvider(params),
          (_, __) => sortEmits++,
        );
        addTearDown(sortSubscription.close);
        final countSubscription = container.listen<int>(
          selectedMediaCountProvider(params),
          (_, __) => countEmits++,
        );
        addTearDown(countSubscription.close);

        // Paging the window changes the resident list but neither the sort
        // option nor the selection count: select() suppresses both.
        await vm.loadMore();
        expect(sortEmits, 0);
        expect(countEmits, 0);

        // A real selection change notifies exactly once, and only the count
        // slice. The derived value is read first (pulling the selector
        // update through), then the notification is asserted.
        vm.toggleMediaSelection('v-000');
        expect(container.read(selectedMediaCountProvider(params)), 1);
        expect(countEmits, 1);
        expect(sortEmits, 0);

        // With the count listener proven live, a further window change stays
        // quiet on it.
        await vm.loadMore();
        expect(countEmits, 1);
        expect(sortEmits, 0);

        // A real sort change notifies only the sort slice: the reload commits
        // asynchronously, so poll for the new sort before asserting.
        vm.changeSortOption(MediaSortOption.nameDescending);
        await _pollUntil(
          () =>
              container.read(mediaGridSortProvider(params)) ==
              MediaSortOption.nameDescending,
          reason: 'sort change never committed after the reload',
        );
        expect(sortEmits, 1);
        expect(countEmits, 1);
      },
    );

    test('mutation arriving during refresh is not lost', () async {
      final media = <MediaEntity>[
        pagedEntity('k-1', '/dir1'),
        pagedEntity('k-2', '/dir1'),
      ];
      final repo = pagedRepo(media);
      final container = pagedContainer(
        repo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);

      final loading = vm.loadMedia();
      // Deletion lands while state is still loading; it must be deferred
      // and applied to the result rather than dropped.
      container.read(mediaMutationBusProvider.notifier).publishDeleted([
        pagedEntity('k-1', '/dir1'),
      ]);
      await loading;
      // The deferred mutation applies after the load commits: poll for its
      // effect instead of sleeping a fixed window.
      await _pollUntil(() {
        final state = container.read(mediaViewModelProvider(params));
        return state is MediaLoaded && state.media.every((m) => m.id != 'k-1');
      }, reason: 'deferred delete of k-1 never applied after the refresh');

      final state = container.read(mediaViewModelProvider(params));
      expect(state, isA<MediaLoaded>());
      expect(
        (state as MediaLoaded).media.map((m) => m.id),
        isNot(contains('k-1')),
      );
    });

    test('initial reveal does not retain every entity', () async {
      final media = <MediaEntity>[
        for (var i = 0; i < 400; i++) pagedEntity('r-$i', '/dir1'),
      ];
      final repo = pagedRepo(media);
      final container = pagedContainer(
        repo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();

      final local = await vm.ensureMediaVisible('r-399');
      expect(local, isNotNull);
      expect(
        vm.residentCount,
        lessThanOrEqualTo(
          MediaViewModel.gridPageSize * MediaViewModel.maxResidentPages,
        ),
      );
      expect(vm.totalCount, 400);
    });

    test('one repository-owned persistence pass, no VM cache writes', () async {
      final media = <MediaEntity>[
        pagedEntity('p-1', '/dir1', tags: const ['kept']),
      ];
      final repo = pagedRepo(media);
      final localCache = MockIsarMediaDataSource();
      when(localCache.getMedia()).thenAnswer((_) async => <MediaModel>[]);
      when(
        localCache.getMediaForDirectory(any),
      ).thenAnswer((_) async => <MediaModel>[]);
      when(localCache.removeMediaForDirectory(any)).thenAnswer((_) async {});
      when(localCache.upsertMedia(any)).thenAnswer((_) async {});
      final container = pagedContainer(
        repo,
        localCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();
      // The constructor auto-loads once; reset and verify a single
      // repository-owned pass per explicit refresh with no VM cache writes.
      repo.refreshCalls = 0;
      clearInteractions(localCache);
      await vm.loadMedia();

      expect(repo.refreshCalls, 1);
      verifyNever(localCache.getMediaForDirectory(any));
      verifyNever(localCache.removeMediaForDirectory(any));
      verifyNever(localCache.upsertMedia(any));
      final state =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(state.media.single.tagIds, contains('kept'));
    });

    test(
      'whole-result viewer walk signals truncation instead of hiding it',
      () async {
        final media = <MediaEntity>[
          for (var i = 0; i < 2050; i++) pagedEntity('w-$i', '/dir1'),
        ];
        final repo = pagedRepo(media);
        final container = pagedContainer(
          repo,
          mediaCache,
          favoritesRepository,
          updateDirectoryAccessUseCase,
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );
        final vm = container.read(mediaViewModelProvider(params).notifier);
        await vm.loadMedia();
        expect(vm.totalCount, 2050);

        final result = await vm.wholeResultForViewerResult();
        // Bounded to 2000 entities out of 2050: partial, and observable.
        expect(result.items, hasLength(2000));
        expect(result.truncated, isTrue);
        expect(result.totalCount, 2050);

        // A small result walks to completion with no truncation signal.
        final smallResult = await vm.wholeResultForViewerResult(maxItems: 5000);
        expect(smallResult.items, hasLength(2050));
        expect(smallResult.truncated, isFalse);
      },
    );

    test('selectAll signals truncation at the page work bound', () async {
      // Production page geometry (100/page): the partial-selection count is
      // pages x page size, never a 1-item-page artifact where the count
      // merely equals the page count.
      final repo = ArithmeticPagedRepository(50000);
      final container = pagedContainer(
        repo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();
      expect(vm.totalCount, 50000);

      await vm.selectAll();

      // The walk stopped at the work bound with pages remaining: the partial
      // selection is observable instead of silent.
      expect(vm.lastSelectAllTruncated, isTrue);
      expect(
        vm.selectedMediaCount,
        (MediaViewModel.viewerWorkPageCap + 1) * MediaViewModel.gridPageSize,
      );
      // Every fetch (including the initial load) used production geometry.
      expect(repo.servedPageSizes, isNotEmpty);
      for (final size in repo.servedPageSizes) {
        expect(size, MediaViewModel.gridPageSize);
      }

      // A result covered inside the bound selects everything with no signal.
      final smallRepo = ArithmeticPagedRepository(10);
      final smallContainer = pagedContainer(
        smallRepo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(smallContainer.dispose);
      addTearDown(
        smallContainer.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final smallVm = smallContainer.read(
        mediaViewModelProvider(params).notifier,
      );
      await smallVm.loadMedia();
      await smallVm.selectAll();
      expect(smallVm.lastSelectAllTruncated, isFalse);
      expect(smallVm.selectedMediaCount, 10);
    });

    test('selectAll leaves the resident grid window unchanged', () async {
      final media = <MediaEntity>[
        for (var i = 0; i < 350; i++) pagedEntity('g-$i', '/dir1'),
      ];
      final repo = pagedRepo(media);
      final container = pagedContainer(
        repo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();
      final before =
          (container.read(mediaViewModelProvider(params)) as MediaLoaded).media
              .map((m) => m.id)
              .toList();

      await vm.selectAll();

      expect(vm.selectedMediaCount, 350);
      expect(vm.lastSelectAllTruncated, isFalse);
      final after =
          (container.read(mediaViewModelProvider(params)) as MediaLoaded).media
              .map((m) => m.id)
              .toList();
      // The whole-result walk re-anchors to the pre-selectAll window: the
      // grid shows exactly what it showed before selecting.
      expect(after, before);
    });

    test(
      'page failures keep the current window without async errors',
      () async {
        final media = <MediaEntity>[
          for (var i = 0; i < 350; i++) pagedEntity('f-$i', '/dir1'),
        ];
        final repo = FailingPagedRepository(media);
        final container = pagedContainer(
          repo,
          mediaCache,
          favoritesRepository,
          updateDirectoryAccessUseCase,
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );
        final vm = container.read(mediaViewModelProvider(params).notifier);
        await vm.loadMedia();
        final window =
            (container.read(mediaViewModelProvider(params)) as MediaLoaded)
                .media
                .map((m) => m.id)
                .toList();
        repo.armed = true;

        // Each future completes normally (no unhandled async error) and the
        // resident window is retained.
        await vm.loadMore();
        var state =
            container.read(mediaViewModelProvider(params)) as MediaLoaded;
        expect(state.media.map((m) => m.id).toList(), window);
        expect(state.isLoadingMore, isFalse);

        await vm.ensurePage(2);
        state = container.read(mediaViewModelProvider(params)) as MediaLoaded;
        expect(state.media.map((m) => m.id).toList(), window);

        await vm.selectAll();
        state = container.read(mediaViewModelProvider(params)) as MediaLoaded;
        expect(vm.selectedMediaCount, 0);
        expect(state.media.map((m) => m.id).toList(), window);
      },
    );

    test('a mid-walk filter change aborts instead of mixing queries', () async {
      final media = <MediaEntity>[
        for (var i = 0; i < 250; i++) pagedEntity('m-$i', '/dir1'),
      ];
      final repo = GateOncePagedRepository(media);
      final container = pagedContainer(
        repo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();

      repo.gateNextPageZero = true;
      final walk = vm.wholeResultForViewerResult();
      // The walk's page-0 fetch is now gated; change the filter mid-walk.
      // The reload below runs on the new filter while the walk is parked.
      vm.searchMedia('zzz-no-such-media');
      final gatedQuery = repo.gatedQuery!;
      final shadow = PagedInMemoryMediaRepository(media);
      repo.gate!.complete(await shadow.queryMediaPage(gatedQuery));
      final result = await walk;
      // The epoch moved mid-walk: the partial walk is reported, never a
      // mixed-query list presented as whole.
      expect(result.truncated, isTrue);
      // The reload kicked off by the filter change runs unawaited: poll until
      // it commits (an empty result lands on MediaEmpty) instead of sleeping
      // a fixed window before asserting what it fetched.
      await _pollUntil(
        () => container.read(mediaViewModelProvider(params)) is MediaEmpty,
        reason: 'filter-change reload never committed after the aborted walk',
      );
      // The walk never fetched page 1 (which the new filter would have
      // answered): every page-1 fetch would carry the changed search.
      expect(repo.seenQueries.where((q) => q.pageIndex == 1), isEmpty);
    });

    test('a truncated first page surfaces on the loaded state', () async {
      final media = <MediaEntity>[
        for (var i = 0; i < 250; i++) pagedEntity('c-$i', '/dir1'),
      ];
      final repo = TruncatingPagedRepository(media);
      final container = pagedContainer(
        repo,
        mediaCache,
        favoritesRepository,
        updateDirectoryAccessUseCase,
      );
      addTearDown(container.dispose);
      addTearDown(
        container.listen(mediaViewModelProvider(params), (_, __) {}).close,
      );
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();

      // The truncation signal is state, not just a log line: screens can
      // show a banner instead of a capped window presented as whole.
      final state = container.read(mediaViewModelProvider(params));
      expect(state, isA<MediaLoaded>());
      expect((state as MediaLoaded).isTruncated, isTrue);

      // selectAll stays consistent with the viewer walk on truncated data.
      await vm.selectAll();
      expect(vm.lastSelectAllTruncated, isTrue);
    });

    test(
      'an out-of-order older page never overwrites a newer commit',
      () async {
        final media = <MediaEntity>[
          for (var i = 0; i < 300; i++) pagedEntity('o-$i', '/dir1'),
        ];
        final repo = PerPageGenerationRepository(media, const <int, int>{2: 3});
        final container = pagedContainer(
          repo,
          mediaCache,
          favoritesRepository,
          updateDirectoryAccessUseCase,
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );
        final vm = container.read(mediaViewModelProvider(params).notifier);
        await vm.loadMedia();
        expect(vm.currentGeneration, 0);

        await vm.ensurePage(1);
        expect(vm.currentGeneration, 0);
        final committed =
            (container.read(mediaViewModelProvider(params)) as MediaLoaded)
                .media
                .map((m) => m.id)
                .toList();

        // Page 2 arrives from an older generation: it must be dropped, not
        // adopted, so the newer commit survives.
        await vm.ensurePage(2);
        expect(vm.currentGeneration, 0);
        final state = container.read(mediaViewModelProvider(params));
        expect(state, isA<MediaLoaded>());
        expect(
          (state as MediaLoaded).media.map((m) => m.id).toList(),
          committed,
        );
        expect(committed, isNotEmpty);
      },
    );

    test(
      'a newer generation preserves the window instead of collapsing it',
      () async {
        final media = <MediaEntity>[
          for (var i = 0; i < 250; i++)
            pagedEntity('n-${i.toString().padLeft(3, '0')}', '/dir1'),
        ];
        final repo = pagedRepo(media);
        final container = pagedContainer(
          repo,
          mediaCache,
          favoritesRepository,
          updateDirectoryAccessUseCase,
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );
        final vm = container.read(mediaViewModelProvider(params).notifier);
        await vm.loadMedia();
        expect(vm.currentGeneration, 0);
        expect(vm.residentCount, MediaViewModel.gridPageSize);

        // An external write bumps the cache generation (the tag-batch, delete,
        // transfer or rescan scenario).
        await repo.updateMediaTags('n-000', const <String>['touched']);
        final live = (await repo.queryMediaPage(
          MediaQuery(
            directoryIds: <String>[generateDirectoryId('/dir1')],
            targetDirectoryPath: '/dir1',
            pageSize: 1,
          ),
        )).generation;
        expect(live, greaterThan(vm.currentGeneration));

        // Scrolling after the bump re-fetches the resident window at the live
        // generation and swaps atomically: page 0 survives alongside page 1
        // instead of collapsing to the single just-fetched page.
        await vm.ensurePage(1);
        expect(vm.currentGeneration, live);
        final state = container.read(mediaViewModelProvider(params));
        expect(state, isA<MediaLoaded>());
        final ids = (state as MediaLoaded).media.map((m) => m.id).toList();
        expect(ids.length, 2 * MediaViewModel.gridPageSize);
        expect(ids.take(MediaViewModel.gridPageSize).toList(), <String>[
          for (var i = 0; i < 100; i++) 'n-${i.toString().padLeft(3, '0')}',
        ]);
      },
    );

    test(
      'a tag batch followed by a scroll keeps the window (generation sync)',
      () async {
        final media = <MediaEntity>[
          for (var i = 0; i < 250; i++)
            pagedEntity('t-${i.toString().padLeft(3, '0')}', '/dir1'),
        ];
        final repo = pagedRepo(media);
        final container = pagedContainer(
          repo,
          mediaCache,
          favoritesRepository,
          updateDirectoryAccessUseCase,
          assignTagUseCase: AssignTagUseCase(
            directoryRepository: directoryRepository,
            mediaRepository: repo,
          ),
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );
        final vm = container.read(mediaViewModelProvider(params).notifier);
        await vm.loadMedia();

        // Tag two resident rows through the real assign-tag path: the
        // repository bumps its generation and the VM adopts it locally.
        vm.selectMediaRange(const ['t-000', 't-001']);
        await vm.applyTagsToSelection(const ['applied']);
        final live = (await repo.queryMediaPage(
          MediaQuery(
            directoryIds: <String>[generateDirectoryId('/dir1')],
            targetDirectoryPath: '/dir1',
            pageSize: 1,
          ),
        )).generation;
        expect(vm.currentGeneration, live);

        // The next scroll loads the next page without discarding the first:
        // the window survives the tag write.
        await vm.loadMore();
        final state = container.read(mediaViewModelProvider(params));
        expect(state, isA<MediaLoaded>());
        final loaded = state as MediaLoaded;
        final ids = loaded.media.map((m) => m.id).toList();
        expect(ids.length, 2 * MediaViewModel.gridPageSize);
        expect(ids.take(2).toList(), <String>['t-000', 't-001']);
        final byId = {for (final m in loaded.media) m.id: m};
        expect(byId['t-000']!.tagIds, contains('applied'));
      },
    );

    test(
      'a mid-walk generation change aborts the viewer walk as truncated',
      () async {
        final media = <MediaEntity>[
          for (var i = 0; i < 250; i++)
            pagedEntity('w-${i.toString().padLeft(3, '0')}', '/dir1'),
        ];
        // Page 1+ serves a newer generation: a write landed mid-walk.
        final repo = PerPageGenerationRepository(media, const <int, int>{
          1: 7,
          2: 7,
        });
        final container = pagedContainer(
          repo,
          mediaCache,
          favoritesRepository,
          updateDirectoryAccessUseCase,
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );
        final vm = container.read(mediaViewModelProvider(params).notifier);
        await vm.loadMedia();

        final result = await vm.wholeResultForViewerResult(maxItems: 5000);
        // No mixed-generation list: the walk stopped at the move and reports
        // the partial result instead of concatenating two orderings.
        expect(result.truncated, isTrue);
        expect(result.items.length, MediaViewModel.gridPageSize);
        expect(result.items.map((m) => m.id).toList(), <String>[
          for (var i = 0; i < 100; i++) 'w-${i.toString().padLeft(3, '0')}',
        ]);
      },
    );

    test(
      'a mid-walk generation change aborts selectAll as truncated',
      () async {
        final media = <MediaEntity>[
          for (var i = 0; i < 250; i++)
            pagedEntity('v-${i.toString().padLeft(3, '0')}', '/dir1'),
        ];
        final repo = PerPageGenerationRepository(media, const <int, int>{
          1: 9,
          2: 9,
        });
        final container = pagedContainer(
          repo,
          mediaCache,
          favoritesRepository,
          updateDirectoryAccessUseCase,
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );
        final vm = container.read(mediaViewModelProvider(params).notifier);
        await vm.loadMedia();
        final before =
            (container.read(mediaViewModelProvider(params)) as MediaLoaded)
                .media
                .map((m) => m.id)
                .toList();

        await vm.selectAll();

        expect(vm.lastSelectAllTruncated, isTrue);
        // Only the first-generation page was collected; the window is
        // unchanged by the aborted walk.
        expect(vm.selectedMediaCount, MediaViewModel.gridPageSize);
        final after =
            (container.read(mediaViewModelProvider(params)) as MediaLoaded)
                .media
                .map((m) => m.id)
                .toList();
        expect(after, before);
      },
    );

    test(
      'an evicted-page delete recounts totalCount and prunes selection',
      () async {
        final media = <MediaEntity>[
          for (var i = 0; i < 250; i++)
            pagedEntity('x-${i.toString().padLeft(3, '0')}', '/dir1'),
        ];
        final repo = pagedRepo(media);
        final container = pagedContainer(
          repo,
          mediaCache,
          favoritesRepository,
          updateDirectoryAccessUseCase,
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );
        final vm = container.read(mediaViewModelProvider(params).notifier);
        await vm.loadMedia();
        expect(vm.totalCount, 250);

        // Select one resident row and one row on an evicted page (page 2).
        vm.selectMediaRange(const ['x-000', 'x-200']);
        expect(vm.selectedMediaCount, 2);

        // The file operation already removed both rows from the repository.
        repo._media.removeWhere((m) => m.id == 'x-000' || m.id == 'x-200');
        MediaEntity removed(String id) => pagedEntity(id, '/dir1');
        await vm.applyMutation(
          MediaMutation(
            sequence: 1,
            kind: MediaMutationKind.deleted,
            removed: [removed('x-000'), removed('x-200')],
          ),
        );

        // Resident accounting alone would leave totalCount at 249 (only the
        // resident removal seen); the recount converges to the true scope.
        expect(vm.totalCount, 248);
        // Both ids are pruned, including the evicted one whose path was only
        // available via id resolution.
        expect(vm.selectedMediaIds, isEmpty);
        expect(vm.isSelectionMode, isFalse);

        // Directory-contained evicted selection: the selected id was never
        // listed as removed, but it resolves under a removed directory, so
        // later bulk operations must not act on the dead id.
        final deep = MediaEntity(
          id: 'deep-1',
          path: '/dir1/sub/deep.jpg',
          name: 'deep.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: DateTime(2024, 1, 1),
          tagIds: const [],
          directoryId: generateDirectoryId('/dir1/sub'),
        );
        repo._media.add(deep);
        vm.selectMediaRange(const ['deep-1']);
        expect(vm.selectedMediaIds, contains('deep-1'));
        await vm.applyMutation(
          MediaMutation(
            sequence: 2,
            kind: MediaMutationKind.deleted,
            removed: [
              MediaEntity(
                id: 'd-sub',
                path: '/dir1/sub',
                name: 'sub',
                type: MediaType.directory,
                size: 0,
                lastModified: DateTime(2024, 1, 1),
                tagIds: const [],
                directoryId: generateDirectoryId('/dir1'),
              ),
            ],
          ),
        );
        expect(vm.selectedMediaIds, isEmpty);
        expect(vm.isSelectionMode, isFalse);
      },
    );

    test(
      'a failed load clears deferred mutations instead of leaking them',
      () async {
        final media = <MediaEntity>[
          pagedEntity('k-1', '/dir1'),
          pagedEntity('k-2', '/dir1'),
        ];
        final repo = FlakyRefreshRepository(media);
        final container = pagedContainer(
          repo,
          mediaCache,
          favoritesRepository,
          updateDirectoryAccessUseCase,
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );
        final vm = container.read(mediaViewModelProvider(params).notifier);

        repo.failNextRefresh = true;
        final failing = vm.loadMedia();
        // Lands while state is still loading, so it is deferred.
        container.read(mediaMutationBusProvider.notifier).publishDeleted([
          pagedEntity('k-1', '/dir1'),
        ]);
        await failing;
        expect(
          container.read(mediaViewModelProvider(params)),
          isA<MediaError>(),
        );

        // The next successful load must not apply the stale deferred delete.
        await vm.loadMedia();
        final state = container.read(mediaViewModelProvider(params));
        expect(state, isA<MediaLoaded>());
        expect((state as MediaLoaded).media.map((m) => m.id), contains('k-1'));
      },
    );
  });

  group('p3 work avoidance', () {
    ProviderContainer p3container(
      PagedInMemoryMediaRepository repo, {
      AssignTagUseCase? assignTagUseCase,
    }) {
      final useCase = GetMediaUseCase(repo);
      return ProviderContainer(
        overrides: [
          favoritesRepositoryProvider.overrideWith((ref) {
            return FavoritesRepositoryNotifier(favoritesRepository);
          }),
          mediaRepositoryProvider.overrideWith((ref) {
            return MediaRepositoryNotifier(repo);
          }),
          // Explicit provider-count hook: the badge provider counts through
          // getDirectoryMediaCountsForProvider, the VM counts through
          // getDirectoryMediaCounts. No StackTrace sniffing.
          directoryMediaCountsProvider.overrideWith((ref) async {
            final current = ref.watch(mediaRepositoryProvider);
            if (current is _ProviderCountsHook) {
              return (current as _ProviderCountsHook)
                  .getDirectoryMediaCountsForProvider();
            }
            return current.getDirectoryMediaCounts();
          }),
          if (assignTagUseCase != null)
            assignTagUseCaseProvider.overrideWith((ref) => assignTagUseCase),
          mediaViewModelProvider.overrideWithProvider((params) {
            return StateNotifierProvider.autoDispose<
              MediaViewModel,
              MediaState
            >(
              (ref) => MediaViewModel(
                ref,
                params,
                getMediaUseCase: useCase,
                mediaDataSource: mediaCache,
                updateDirectoryAccessUseCase: updateDirectoryAccessUseCase,
              ),
            );
          }),
        ],
      );
    }

    MediaEntity p3entity(
      String id,
      String dir, {
      List<String> tags = const [],
    }) {
      return MediaEntity(
        id: id,
        path: '$dir/$id.jpg',
        name: '$id.jpg',
        type: MediaType.image,
        size: 100,
        lastModified: DateTime(2024, 1, 1),
        tagIds: tags,
        directoryId: generateDirectoryId(dir),
      );
    }

    test('paged loads and tag writes avoid VM count aggregation', () async {
      final repo = P3CountingRepository(<MediaEntity>[
        p3entity('a-001', '/dir1', tags: const ['kept']),
        p3entity('a-002', '/dir1'),
        p3entity('a-003', '/dir1'),
      ]);
      final container = p3container(
        repo,
        assignTagUseCase: AssignTagUseCase(
          directoryRepository: directoryRepository,
          mediaRepository: repo,
        ),
      );
      addTearDown(container.dispose);
      final keepAlive = container.listen(
        mediaViewModelProvider(params),
        (_, __) {},
      );
      addTearDown(keepAlive.close);
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();

      // No badge listener: the VM must not aggregate counts directly, while
      // the entities and generation are still correct.
      expect(repo.directCountsCalls, 0);
      var state = container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(state.media.map((m) => m.id).toList(), <String>[
        'a-001',
        'a-002',
        'a-003',
      ]);
      expect(vm.currentGeneration, 0);
      expect(vm.totalCount, 3);

      // Tag write on a non-tagged sort: badge provider is invalidated for the
      // tiles, but the VM still avoids its own eager aggregation.
      vm.selectMediaRange(const ['a-002']);
      await vm.applyTagsToSelection(const ['fresh']);
      expect(repo.directCountsCalls, 0);
      state = container.read(mediaViewModelProvider(params)) as MediaLoaded;
      final byId = {for (final m in state.media) m.id: m};
      expect(byId['a-002']!.tagIds, contains('fresh'));
      // Generation sync still happens through the page probe, not counts.
      expect(vm.currentGeneration, greaterThan(0));

      // With a badge listener, the provider still refreshes through
      // invalidation (one provider-owned pass per event, not VM + provider).
      final countsSub = container.listen(
        directoryMediaCountsProvider,
        (_, __) {},
      );
      addTearDown(countsSub.close);
      await container.read(directoryMediaCountsProvider.future);
      final afterListenDirect = repo.directCountsCalls;
      final afterListenProvider = repo.providerCountsCalls;
      expect(afterListenProvider, greaterThan(0));
      vm.selectMediaRange(const ['a-003']);
      await vm.applyTagsToSelection(const ['fresh2']);
      await _pollUntil(
        () => repo.providerCountsCalls > afterListenProvider,
        reason: 'badge provider never refreshed after tag write invalidation',
      );
      // No VM-direct aggregation on the non-tagged sort: exactly one
      // provider-owned refresh, not VM-eager plus provider.
      expect(repo.directCountsCalls, afterListenDirect);
      expect(repo.providerCountsCalls, afterListenProvider + 1);
    });

    test(
      'paged-to-tagged transition keeps full order with fresh counts',
      () async {
        const childAlphaPath = '/dir1/alpha';
        const childBetaPath = '/dir1/beta';
        const childEmptyPath = '/dir1/empty';
        MediaEntity dirTile(String id, String path, String name) => MediaEntity(
          id: id,
          path: path,
          name: name,
          type: MediaType.directory,
          size: 0,
          lastModified: DateTime(2024, 1, 1),
          tagIds: const [],
          directoryId: '/dir1',
        );
        MediaEntity child(
          String id,
          String dir,
          String name,
          List<String> tags,
        ) => MediaEntity(
          id: id,
          path: '$dir/$name',
          name: name,
          type: MediaType.image,
          size: 100,
          lastModified: DateTime(2024, 1, 5),
          tagIds: tags,
          directoryId: generateDirectoryId(dir),
        );
        final repo = P3CountingRepository(<MediaEntity>[
          dirTile('dir-alpha', childAlphaPath, 'Alpha'),
          dirTile('dir-beta', childBetaPath, 'Beta'),
          dirTile('dir-empty', childEmptyPath, 'Empty'),
          MediaEntity(
            id: 'file-1',
            path: '/dir1/file-1.jpg',
            name: 'file-1.jpg',
            type: MediaType.image,
            size: 100,
            lastModified: DateTime(2024, 1, 4),
            tagIds: const ['local'],
            directoryId: '/dir1',
          ),
          child('alpha-1', childAlphaPath, '1.jpg', const ['tag-a']),
          child('alpha-2', childAlphaPath, '2.jpg', const <String>[]),
          child('beta-1', childBetaPath, '1.jpg', const ['tag-b']),
        ]);
        final container = p3container(
          repo,
          assignTagUseCase: AssignTagUseCase(
            directoryRepository: directoryRepository,
            mediaRepository: repo,
          ),
        );
        addTearDown(container.dispose);
        final keepAlive = container.listen(
          mediaViewModelProvider(params),
          (_, __) {},
        );
        addTearDown(keepAlive.close);
        final vm = container.read(mediaViewModelProvider(params).notifier);
        await vm.loadMedia();
        expect(repo.directCountsCalls, 0);
        expect(vm.residentCount, 4);
        expect(vm.totalCount, 4);

        vm.changeSortOption(MediaSortOption.taggedPercentageDescending);
        await _pollUntil(
          () =>
              container.read(mediaViewModelProvider(params)) is MediaLoaded &&
              (container.read(mediaViewModelProvider(params)) as MediaLoaded)
                      .sortOption ==
                  MediaSortOption.taggedPercentageDescending &&
              (container.read(mediaViewModelProvider(params)) as MediaLoaded)
                  .media
                  .isNotEmpty,
          reason: 'paged-to-tagged reload never committed',
        );
        // Fresh counts were fetched during the async reload.
        expect(repo.directCountsCalls, greaterThan(0));
        var loaded =
            container.read(mediaViewModelProvider(params)) as MediaLoaded;
        expect(loaded.media.map((m) => m.name).toList(), <String>[
          'Beta',
          'Alpha',
          'Empty',
          'file-1.jpg',
        ]);
        // Full retention: the whole result is resident in tagged mode.
        expect(loaded.totalCount, 4);
        expect(vm.residentCount, 4);

        // Tagging the untagged alpha child makes Alpha 2/2 (100%, count 2),
        // which outranks Beta 1/1 (100%, count 1) on the descending tie-break.
        // Resolve the child id through the repository (not resident).
        final alphaUntagged = (await repo.resolveMediaByIds(const [
          'alpha-2',
        ])).single;
        expect(alphaUntagged.tagIds, isEmpty);
        vm.selectMediaRange(const ['alpha-2']);
        final countsBefore = repo.directCountsCalls;
        await vm.applyTagsToSelection(const ['tag-a']);
        // Tag write on a tagged sort refreshes counts directly.
        expect(repo.directCountsCalls, greaterThan(countsBefore));
        loaded = container.read(mediaViewModelProvider(params)) as MediaLoaded;
        // Selection survives the tagged write; viewer sees the same order.
        expect(loaded.selectedMediaIds, contains('alpha-2'));
        final viewer = await vm.wholeResultForViewerResult(maxItems: 5000);
        expect(viewer.truncated, isFalse);
        expect(
          viewer.items.map((m) => m.name).toList(),
          loaded.media.map((m) => m.name).toList(),
        );
      },
    );

    test('paged-to-tagged stale reload is rejected', () async {
      MediaEntity tile(String id, String name) => MediaEntity(
        id: id,
        path: '/dir1/$name',
        name: name,
        type: MediaType.image,
        size: 100,
        lastModified: DateTime(2024, 1, 1),
        tagIds: const [],
        directoryId: '/dir1',
      );
      final repo = P3RefreshGateRepository(<MediaEntity>[
        tile('s-001', 's-001.jpg'),
        tile('s-002', 's-002.jpg'),
      ]);
      final container = p3container(repo);
      addTearDown(container.dispose);
      final keepAlive = container.listen(
        mediaViewModelProvider(params),
        (_, __) {},
      );
      addTearDown(keepAlive.close);
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();
      expect(vm.totalCount, 2);

      // Park the first paged-to-tagged reload inside its refresh.
      repo.gateNextRefresh = true;
      vm.changeSortOption(MediaSortOption.taggedPercentageDescending);
      await _pollUntil(
        () => repo.refreshGate != null,
        reason: 'tagged reload never reached the gated refresh',
      );
      // Supersede it with a second tagged reload on a newer epoch.
      vm.changeSortOption(MediaSortOption.taggedPercentageAscending);
      // Complete the stale refresh late: it must be dropped.
      final shadow = PagedInMemoryMediaRepository(
        List<MediaEntity>.from(repo._media),
      );
      repo.refreshGate!.complete(
        await shadow.getMediaForDirectoryPath('/dir1'),
      );
      await _pollUntil(
        () =>
            container.read(mediaViewModelProvider(params)) is MediaLoaded &&
            (container.read(mediaViewModelProvider(params)) as MediaLoaded)
                    .sortOption ==
                MediaSortOption.taggedPercentageAscending,
        reason: 'live tagged reload never committed after stale completion',
      );
      final loaded =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(loaded.sortOption, MediaSortOption.taggedPercentageAscending);
      expect(loaded.totalCount, 2);
    });

    test('identical ensurePage calls share one fetch', () async {
      final repo = P3DelayRepository(<MediaEntity>[
        for (var i = 0; i < 350; i++) p3entity('c-$i', '/dir1'),
      ], pageDelay: const Duration(milliseconds: 50));
      final container = p3container(repo);
      addTearDown(container.dispose);
      final keepAlive = container.listen(
        mediaViewModelProvider(params),
        (_, __) {},
      );
      addTearDown(keepAlive.close);
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();
      repo.pageCallsByIndex.clear();

      await Future.wait([vm.ensurePage(1), vm.ensurePage(1)]);
      expect(repo.pageCallsByIndex[1], 1);
      final state =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(state.media.length, 2 * MediaViewModel.gridPageSize);
    });

    test('overlapping range calls share pages', () async {
      final repo = P3DelayRepository(<MediaEntity>[
        for (var i = 0; i < 500; i++) p3entity('r-$i', '/dir1'),
      ], pageDelay: const Duration(milliseconds: 30));
      final container = p3container(repo);
      addTearDown(container.dispose);
      final keepAlive = container.listen(
        mediaViewModelProvider(params),
        (_, __) {},
      );
      addTearDown(keepAlive.close);
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();
      repo.pageCallsByIndex.clear();

      await Future.wait([
        vm.ensureVisibleRange(0, 199),
        vm.ensureVisibleRange(100, 299),
      ]);
      // Pages 0..2 covered by both ranges; page 0 was already resident, so
      // pages 1 and 2 were each fetched once despite the overlap.
      expect(repo.pageCallsByIndex[1], 1);
      expect(repo.pageCallsByIndex[2], 1);
    });

    test('ensurePage failures permit retries', () async {
      // Failures are injected at the PagedInMemory layer, which the delay
      // repo does not model; emulate with a dedicated failing repo instead.
      final failing = FailingPagedRepository(<MediaEntity>[
        for (var i = 0; i < 350; i++)
          p3entity('f-${i.toString().padLeft(3, '0')}', '/dir1'),
      ]);
      final failContainer = p3container(failing);
      addTearDown(failContainer.dispose);
      final keepAlive = failContainer.listen(
        mediaViewModelProvider(params),
        (_, __) {},
      );
      addTearDown(keepAlive.close);
      final failVm = failContainer.read(
        mediaViewModelProvider(params).notifier,
      );
      await failVm.loadMedia();
      final before =
          (failContainer.read(mediaViewModelProvider(params)) as MediaLoaded)
              .media
              .map((m) => m.id)
              .toList();
      failing.armed = true;
      await failVm.ensurePage(2);
      var state =
          failContainer.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(state.media.map((m) => m.id).toList(), before);
      failing.armed = false;
      await failVm.ensurePage(2);
      state = failContainer.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(state.media.length, greaterThan(before.length));
      expect(state.media.map((m) => m.id), contains('f-200'));
    });

    test('different epochs do not share stale work', () async {
      final repo = P3GatePageRepository(<MediaEntity>[
        for (var i = 0; i < 350; i++) p3entity('e-$i', '/dir1'),
      ]);
      final container = p3container(repo);
      addTearDown(container.dispose);
      final keepAlive = container.listen(
        mediaViewModelProvider(params),
        (_, __) {},
      );
      addTearDown(keepAlive.close);
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();

      repo.gatedPage = 1;
      final parked = vm.ensurePage(1);
      await _pollUntil(
        () => repo.gate != null,
        reason: 'ensurePage never parked in the gated fetch',
      );
      // A filter change bumps the epoch: the second request must not share
      // the parked stale fetch, so it fetches on its own epoch.
      vm.searchMedia('e-1');
      await _pollUntil(() {
        final s = container.read(mediaViewModelProvider(params));
        return s is MediaLoaded && s.searchQuery == 'e-1';
      }, reason: 'filter-change reload never committed');
      expect(repo.pageCallsByIndex[1], 1);
      final second = vm.ensurePage(1);
      await second;
      // The new-epoch request fetched on its own: two repo calls for page 1.
      expect(repo.pageCallsByIndex[1], 2);
      final shadow = PagedInMemoryMediaRepository(
        List<MediaEntity>.from(repo._media),
      );
      repo.gate!.complete(await shadow.queryMediaPage(repo.gatedQuery!));
      await parked;
      // The stale completion publishes nothing on the new epoch.
      final after =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(after.searchQuery, 'e-1');
      expect(after.media, isNotEmpty);
      for (final m in after.media) {
        expect(
          m.name.toLowerCase().contains('e-1') ||
              m.path.toLowerCase().contains('e-1'),
          isTrue,
          reason: 'stale unfiltered row ${m.id} leaked into the new epoch',
        );
      }
    });

    test('disposal during ensurePage publishes nothing', () async {
      final repo = P3GatePageRepository(<MediaEntity>[
        p3entity('d-1', '/dir1'),
        p3entity('d-2', '/dir1'),
        for (var i = 0; i < 150; i++) p3entity('d-x-$i', '/dir1'),
      ]);
      final container = p3container(repo);
      addTearDown(container.dispose);
      final keepAlive = container.listen(
        mediaViewModelProvider(params),
        (_, __) {},
      );
      addTearDown(keepAlive.close);
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();
      final before =
          (container.read(mediaViewModelProvider(params)) as MediaLoaded).media
              .map((m) => m.id)
              .toList();
      final beforeResident = vm.residentCount;
      final beforeTotal = vm.totalCount;
      // Direct notifier listener stays attached across the container disposal
      // below (container listens drive auto-dispose; a notifier addListener
      // does not). It only covers the pre-dispose window: StateNotifier
      // clears listeners at dispose, so a post-dispose emission cannot land
      // here — it surfaces as a thrown StateError on `await parked` or as
      // a resident/total advance below. The post-dispose discriminator is
      // therefore the thrown error plus the resident/total equality, not
      // this list. Removing the post-fetch mounted/epoch/generation guard
      // must make this test fail (via the error path or a resident/total
      // advance below).
      final directEmits = <MediaState>[];
      final removeDirect = vm.addListener(
        directEmits.add,
        fireImmediately: false,
      );
      addTearDown(removeDirect);
      repo.gatedPage = 1;
      final parked = vm.ensurePage(1);
      await _pollUntil(
        () => repo.gate != null,
        reason: 'ensurePage never parked before dispose',
      );
      // Disposing drops the container subscriptions; the parked fetch must
      // complete silently against a dead view model. Capture the pre-dispose
      // window first: reading vm.state after dispose throws (debug guard).
      final preDisposeState = vm.state;
      keepAlive.close();
      await container.pump();
      final shadow = PagedInMemoryMediaRepository(
        List<MediaEntity>.from(repo._media),
      );
      repo.gate!.complete(await shadow.queryMediaPage(repo.gatedQuery!));
      await parked;
      await container.pump();
      // Nothing was emitted on the dead instance after disposal started ...
      expect(directEmits, isEmpty);
      // ... and the dead instance did not advance its resident window or
      // total across the parked completion (a removed guard would store page
      // 1 and grow residence before emitting).
      expect(vm.residentCount, beforeResident);
      expect(vm.totalCount, beforeTotal);
      // ... the view model held its pre-dispose window at disposal time ...
      expect(preDisposeState, isA<MediaLoaded>());
      expect(
        (preDisposeState as MediaLoaded).media.map((m) => m.id).toList(),
        before,
      );
      // ... and the provider now serves a fresh instance.
      final fresh = container.read(mediaViewModelProvider(params).notifier);
      expect(identical(fresh, vm), isFalse);
    });

    test('registry-capacity overflow still completes', () async {
      final repo = P3DelayRepository(<MediaEntity>[
        for (var i = 0; i < 1000; i++) p3entity('o-$i', '/dir1'),
      ], pageDelay: const Duration(milliseconds: 20));
      final container = p3container(repo);
      addTearDown(container.dispose);
      final keepAlive = container.listen(
        mediaViewModelProvider(params),
        (_, __) {},
      );
      addTearDown(keepAlive.close);
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();
      repo.pageCallsByIndex.clear();
      // More distinct pages than the bounded registry holds, all at once:
      // every request still completes (bypassed ones fetch directly).
      await Future.wait(<Future<void>>[
        for (var p = 1; p <= 9; p++) vm.ensurePage(p),
      ]);
      for (var p = 1; p <= 9; p++) {
        expect(repo.pageCallsByIndex[p], 1, reason: 'page $p fetched once');
      }
      final state =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      expect(state, isA<MediaLoaded>());
      expect(
        vm.residentCount,
        lessThanOrEqualTo(
          MediaViewModel.gridPageSize * MediaViewModel.maxResidentPages,
        ),
      );
    });

    test('selectAll across pages keeps resident window identical', () async {
      final repo = P3CountingRepository(<MediaEntity>[
        for (var i = 0; i < 350; i++)
          p3entity('g-${i.toString().padLeft(3, '0')}', '/dir1'),
      ]);
      final container = p3container(repo);
      addTearDown(container.dispose);
      final keepAlive = container.listen(
        mediaViewModelProvider(params),
        (_, __) {},
      );
      addTearDown(keepAlive.close);
      final vm = container.read(mediaViewModelProvider(params).notifier);
      await vm.loadMedia();
      final beforeState =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      final beforeIds = beforeState.media.map((m) => m.id).toList();
      final beforeList = beforeState.media;
      // Only page 0 is resident after the load.
      expect(beforeIds, hasLength(MediaViewModel.gridPageSize));
      repo.pageCallsByIndex.clear();
      final seenLists = <List<MediaEntity>>[];
      final probeSub = container.listen<MediaState>(
        mediaViewModelProvider(params),
        (_, next) {
          if (next is MediaLoaded) {
            seenLists.add(next.media);
          }
        },
      );
      addTearDown(probeSub.close);

      await vm.selectAll();

      expect(vm.selectedMediaCount, 350);
      expect(vm.lastSelectAllTruncated, isFalse);
      expect(vm.selectedMediaIds, <String>{
        for (var i = 0; i < 350; i++) 'g-${i.toString().padLeft(3, '0')}',
      });
      final afterState =
          container.read(mediaViewModelProvider(params)) as MediaLoaded;
      // Resident window untouched: same ids, same list identity throughout.
      // The walk fetched each page once to collect ids but stored none.
      expect(afterState.media.map((m) => m.id).toList(), beforeIds);
      expect(identical(afterState.media, beforeList), isTrue);
      for (final list in seenLists) {
        expect(identical(list, beforeList), isTrue);
      }
      expect(repo.pageCallsByIndex[0], 1);
      expect(repo.pageCallsByIndex[1], 1);
      expect(repo.pageCallsByIndex[2], 1);
      expect(repo.pageCallsByIndex[3], 1);

      // Subsequent LRU eviction still works after the walk.
      await vm.ensurePage(1);
      await vm.ensurePage(2);
      await vm.ensurePage(3);
      // Pages 1,2 hold 100 each; page 3 holds the 50-item tail of 350.
      expect(vm.residentCount, 2 * MediaViewModel.gridPageSize + 50);
      final ids =
          (container.read(mediaViewModelProvider(params)) as MediaLoaded).media
              .map((m) => m.id)
              .toSet();
      expect(ids.contains('g-000'), isFalse);
      expect(vm.selectedMediaCount, 350);
    });

    test(
      'selectAll truncation, limits, failures and mid-walk changes',
      () async {
        // Truncated evaluation window reports partial selection.
        final truncRepo = TruncatingPagedRepository(<MediaEntity>[
          for (var i = 0; i < 250; i++) p3entity('t-$i', '/dir1'),
        ]);
        final truncContainer = p3container(truncRepo);
        addTearDown(truncContainer.dispose);
        final truncKeepAlive = truncContainer.listen(
          mediaViewModelProvider(params),
          (_, __) {},
        );
        addTearDown(truncKeepAlive.close);
        final truncVm = truncContainer.read(
          mediaViewModelProvider(params).notifier,
        );
        await truncVm.loadMedia();
        await truncVm.selectAll();
        expect(truncVm.lastSelectAllTruncated, isTrue);

        // Work bound at production geometry.
        final bigRepo = ArithmeticPagedRepository(50000);
        final bigContainer = p3container(bigRepo);
        addTearDown(bigContainer.dispose);
        final bigKeepAlive = bigContainer.listen(
          mediaViewModelProvider(params),
          (_, __) {},
        );
        addTearDown(bigKeepAlive.close);
        final bigVm = bigContainer.read(
          mediaViewModelProvider(params).notifier,
        );
        await bigVm.loadMedia();
        await bigVm.selectAll();
        expect(bigVm.lastSelectAllTruncated, isTrue);
        expect(
          bigVm.selectedMediaCount,
          (MediaViewModel.viewerWorkPageCap + 1) * MediaViewModel.gridPageSize,
        );

        // Failures keep the window and select nothing.
        final failRepo = FailingPagedRepository(<MediaEntity>[
          for (var i = 0; i < 350; i++) p3entity('x-$i', '/dir1'),
        ]);
        final failContainer = p3container(failRepo);
        addTearDown(failContainer.dispose);
        final failKeepAlive = failContainer.listen(
          mediaViewModelProvider(params),
          (_, __) {},
        );
        addTearDown(failKeepAlive.close);
        final failVm = failContainer.read(
          mediaViewModelProvider(params).notifier,
        );
        await failVm.loadMedia();
        final failBefore =
            (failContainer.read(mediaViewModelProvider(params)) as MediaLoaded)
                .media
                .map((m) => m.id)
                .toList();
        failRepo.armed = true;
        await failVm.selectAll();
        expect(failVm.selectedMediaCount, 0);
        expect(
          (failContainer.read(mediaViewModelProvider(params)) as MediaLoaded)
              .media
              .map((m) => m.id)
              .toList(),
          failBefore,
        );

        // Mid-walk query change aborts instead of mixing queries.
        final gateRepo = GateOncePagedRepository(<MediaEntity>[
          for (var i = 0; i < 250; i++) p3entity('q-$i', '/dir1'),
        ]);
        final gateContainer = p3container(gateRepo);
        addTearDown(gateContainer.dispose);
        final gateKeepAlive = gateContainer.listen(
          mediaViewModelProvider(params),
          (_, __) {},
        );
        addTearDown(gateKeepAlive.close);
        final gateVm = gateContainer.read(
          mediaViewModelProvider(params).notifier,
        );
        await gateVm.loadMedia();
        gateRepo.gateNextPageZero = true;
        final walk = gateVm.selectAll();
        // Park inside the walk's page-0 fetch, then change the filter.
        await _pollUntil(
          () => gateRepo.gate != null,
          reason: 'selectAll never parked in its page-0 fetch',
        );
        gateVm.searchMedia('zzz-no-such-media');
        final gatedQuery = gateRepo.gatedQuery!;
        final shadowQ = PagedInMemoryMediaRepository(
          List<MediaEntity>.from(gateRepo._media),
        );
        gateRepo.gate!.complete(await shadowQ.queryMediaPage(gatedQuery));
        await walk;
        // Aborted walks leave no selection (epoch moved before any commit).
        expect(gateVm.selectedMediaCount, 0);
        await _pollUntil(
          () =>
              gateContainer.read(mediaViewModelProvider(params)) is MediaEmpty,
          reason:
              'filter-change reload never committed after aborted selectAll',
        );

        // Mid-walk generation change aborts as truncated with first-page ids.
        final genRepo = PerPageGenerationRepository(
          <MediaEntity>[
            for (var i = 0; i < 250; i++)
              p3entity('v-${i.toString().padLeft(3, '0')}', '/dir1'),
          ],
          const <int, int>{1: 9, 2: 9},
        );
        final genContainer = p3container(genRepo);
        addTearDown(genContainer.dispose);
        final genKeepAlive = genContainer.listen(
          mediaViewModelProvider(params),
          (_, __) {},
        );
        addTearDown(genKeepAlive.close);
        final genVm = genContainer.read(
          mediaViewModelProvider(params).notifier,
        );
        await genVm.loadMedia();
        await genVm.selectAll();
        expect(genVm.lastSelectAllTruncated, isTrue);
        expect(genVm.selectedMediaCount, MediaViewModel.gridPageSize);
      },
    );
  });

  group('round-2 fix-1 regressions', () {
    ProviderContainer legacyContainer(
      InMemoryMediaRepository repo, {
      AssignTagUseCase? assignTagUseCase,
    }) {
      final useCase = GetMediaUseCase(repo);
      return ProviderContainer(
        overrides: [
          favoritesRepositoryProvider.overrideWith((ref) {
            return FavoritesRepositoryNotifier(favoritesRepository);
          }),
          mediaRepositoryProvider.overrideWith((ref) {
            return MediaRepositoryNotifier(repo);
          }),
          if (assignTagUseCase != null)
            assignTagUseCaseProvider.overrideWith((ref) => assignTagUseCase),
          mediaViewModelProvider.overrideWithProvider((params) {
            return StateNotifierProvider.autoDispose<
              MediaViewModel,
              MediaState
            >(
              (ref) => MediaViewModel(
                ref,
                params,
                getMediaUseCase: useCase,
                mediaDataSource: mediaCache,
                updateDirectoryAccessUseCase: updateDirectoryAccessUseCase,
              ),
            );
          }),
        ],
      );
    }

    InMemoryMediaRepository taggedSubdirRepo() {
      const childAlphaPath = '/dir1/alpha';
      const childBetaPath = '/dir1/beta';
      const childEmptyPath = '/dir1/empty';
      MediaEntity dirTile(String id, String path, String name) => MediaEntity(
        id: id,
        path: path,
        name: name,
        type: MediaType.directory,
        size: 0,
        lastModified: DateTime(2024, 1, 1),
        tagIds: const [],
        directoryId: '/dir1',
      );
      MediaEntity child(
        String id,
        String dir,
        String name,
        List<String> tags,
      ) => MediaEntity(
        id: id,
        path: '$dir/$name',
        name: name,
        type: MediaType.image,
        size: 100,
        lastModified: DateTime(2024, 1, 5),
        tagIds: tags,
        directoryId: generateDirectoryId(dir),
      );
      return InMemoryMediaRepository(<MediaEntity>[
        dirTile('dir-alpha', childAlphaPath, 'Alpha'),
        dirTile('dir-beta', childBetaPath, 'Beta'),
        dirTile('dir-empty', childEmptyPath, 'Empty'),
        MediaEntity(
          id: 'file-1',
          path: '/dir1/file-1.jpg',
          name: 'file-1.jpg',
          type: MediaType.image,
          size: 100,
          lastModified: DateTime(2024, 1, 4),
          tagIds: const ['local'],
          directoryId: '/dir1',
        ),
        child('alpha-1', childAlphaPath, '1.jpg', const ['tag-a']),
        child('alpha-2', childAlphaPath, '2.jpg', const <String>[]),
        child('beta-1', childBetaPath, '1.jpg', const ['tag-b']),
      ]);
    }

    test(
      'changeSortOption to a counts sort refreshes stale counts first',
      () async {
        // Legacy (non-paged) repository: full retention, so the counts map
        // is the only thing the tagged sorts read.
        final repo = taggedSubdirRepo();
        final container = legacyContainer(
          repo,
          assignTagUseCase: AssignTagUseCase(
            directoryRepository: directoryRepository,
            mediaRepository: repo,
          ),
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );

        final viewModel = container.read(
          mediaViewModelProvider(params).notifier,
        );
        await viewModel.loadMedia();
        var loaded =
            container.read(mediaViewModelProvider(params)) as MediaLoaded;
        expect(loaded.media.map((media) => media.name).toList(), <String>[
          'Alpha',
          'Beta',
          'Empty',
          'file-1.jpg',
        ]);

        // Tag the untagged Alpha child under the non-counts sort: the VM
        // skips its eager aggregation, so the counts map is now stale
        // (Alpha 1/2 instead of 2/2).
        viewModel.selectMediaRange(const ['alpha-2']);
        await viewModel.applyTagsToSelection(const ['tag-a']);
        final tagged = (await repo.getAllMedia()).firstWhere(
          (media) => media.id == 'alpha-2',
        );
        expect(tagged.tagIds, <String>['tag-a']);

        // Switching to the counts-dependent sort must observe the fresh
        // counts (Alpha 2/2 outranks Beta 1/1 on the descending tie-break),
        // never the stale order with Beta first.
        viewModel.changeSortOption(MediaSortOption.taggedPercentageDescending);
        await _pollUntil(() {
          final state = container.read(mediaViewModelProvider(params));
          return state is MediaLoaded &&
              state.sortOption == MediaSortOption.taggedPercentageDescending &&
              state.media.isNotEmpty &&
              state.media.first.name == 'Alpha';
        }, reason: 'tagged sort never committed with fresh counts');
        loaded = container.read(mediaViewModelProvider(params)) as MediaLoaded;
        expect(loaded.media.map((media) => media.name).toList(), <String>[
          'Alpha',
          'Beta',
          'Empty',
          'file-1.jpg',
        ]);
      },
    );

    test(
      'changeSortOption with fresh counts still sorts synchronously',
      () async {
        // Guards the F1 dirty-flag path: when nothing dirtied the counts,
        // the legacy switch stays immediate (no async gap).
        final repo = taggedSubdirRepo();
        final container = legacyContainer(repo);
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );

        final viewModel = container.read(
          mediaViewModelProvider(params).notifier,
        );
        await viewModel.loadMedia();

        viewModel.changeSortOption(MediaSortOption.taggedPercentageDescending);
        final loaded =
            container.read(mediaViewModelProvider(params)) as MediaLoaded;
        expect(loaded.sortOption, MediaSortOption.taggedPercentageDescending);
        expect(loaded.media.map((media) => media.name).toList(), <String>[
          'Beta',
          'Alpha',
          'Empty',
          'file-1.jpg',
        ]);
      },
    );

    test(
      'ensurePage maps a synchronous UnsupportedError to a silent return',
      () async {
        final repo = _SyncThrowPageRepository(<MediaEntity>[
          for (var i = 0; i < 250; i++)
            MediaEntity(
              id: 's-${i.toString().padLeft(3, '0')}',
              path: '/dir1/s-${i.toString().padLeft(3, '0')}.jpg',
              name: 's-${i.toString().padLeft(3, '0')}.jpg',
              type: MediaType.image,
              size: 100,
              lastModified: DateTime(2024, 1, 1),
              tagIds: const [],
              directoryId: generateDirectoryId('/dir1'),
            ),
        ]);
        final useCase = GetMediaUseCase(repo);
        final container = ProviderContainer(
          overrides: [
            favoritesRepositoryProvider.overrideWith((ref) {
              return FavoritesRepositoryNotifier(favoritesRepository);
            }),
            mediaRepositoryProvider.overrideWith((ref) {
              return MediaRepositoryNotifier(repo);
            }),
            mediaViewModelProvider.overrideWithProvider((params) {
              return StateNotifierProvider.autoDispose<
                MediaViewModel,
                MediaState
              >(
                (ref) => MediaViewModel(
                  ref,
                  params,
                  getMediaUseCase: useCase,
                  mediaDataSource: mediaCache,
                  updateDirectoryAccessUseCase: updateDirectoryAccessUseCase,
                ),
              );
            }),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(
          container.listen(mediaViewModelProvider(params), (_, __) {}).close,
        );
        final viewModel = container.read(
          mediaViewModelProvider(params).notifier,
        );
        await viewModel.loadMedia();
        expect(viewModel.totalCount, 250);

        // The repository turns non-paged mid-session while the VM still pages:
        // the synchronous throw must return silently, not fail the future.
        repo.syncThrow = true;
        await viewModel.ensurePage(1);
        final state = container.read(mediaViewModelProvider(params));
        expect(state, isA<MediaLoaded>());
        expect(
          (state as MediaLoaded).media,
          hasLength(MediaViewModel.gridPageSize),
        );
      },
    );

    group('isar bounded bulk writes', () {
      // Bounded-query counts below run against in-memory doubles plus a
      // native-path fake ([_NativeQueryCounter] is an
      // [IsarMediaCollectionStore], so the data source takes the native bulk
      // path). The native-gated test at the end of this group re-proves the
      // path-union bound on a real core (explicit skip when the dylib is
      // absent); the wider real-Isar round-trips live in
      // `isar_query_integration_test.dart` (skipped with
      // `native Isar core unavailable ...` when the dylib is absent). The
      // fake proves the chunking contract (every union/tag batch carries at
      // most [IsarMediaDataSource.tagResolveBatchSize] conditions) while the
      // integration suite proves the same queries execute on a real core.
      const profile = 'fix1-profile';

      // Native core probe for the gated bound below (same layout every
      // native test in this repo probes): the Flutter ephemeral symlink
      // first, then the pub-cache dylib.
      final String? nativeCorePath = _nativeIsarCorePath();
      final bool nativeAvailable = Platform.isMacOS && nativeCorePath != null;
      final Object? nativeSkip = nativeAvailable
          ? null
          : 'native Isar core unavailable (probed Flutter ephemeral '
                'symlink and pub-cache isar_flutter_libs-*/macos/libisar.dylib)';

      setUpAll(() async {
        final coreLibrary = nativeCorePath;
        if (!nativeAvailable || coreLibrary == null) {
          return;
        }
        await Isar.initializeIsarCore(
          libraries: <Abi, String>{
            Abi.macosArm64: coreLibrary,
            Abi.macosX64: coreLibrary,
          },
        );
      });

      MediaModel isarRow(
        String id,
        String dirId, {
        List<String> tags = const <String>[],
        String? path,
      }) {
        return MediaModel(
          id: id,
          path: path ?? '/root/$dirId/$id',
          name: 'Media $id',
          type: MediaType.image,
          size: 1024,
          lastModified: DateTime.utc(2024, 2, 1),
          tagIds: tags,
          directoryId: dirId,
        );
      }

      Future<void> seedIsarDir(
        InMemoryDirectoryCollectionStore store,
        String id,
      ) async {
        await store.put(
          DirectoryModel(
            id: id,
            path: '/root/$id',
            name: 'Directory $id',
            profileIds: const <String>[profile],
            lastModified: DateTime.utc(2024, 1, 1),
          ).toCollection(),
        );
      }

      IsarMediaDataSource isarDataSource({
        required InMemoryMediaCollectionStore mediaStore,
        required InMemoryDirectoryCollectionStore directoryStore,
        required InMemoryTagCollectionStore tagStore,
      }) {
        return IsarMediaDataSource(
          FakeIsarDatabase(),
          profileId: profile,
          mediaStoreBuilder: (_) => mediaStore,
          directoryStoreBuilder: (_) => directoryStore,
          tagStoreBuilder: (_) => tagStore,
        );
      }

      test('upsertMedia writes in bounded batches', () async {
        final media = _PutSizeCounter();
        final directories = InMemoryDirectoryCollectionStore();
        final tags = InMemoryTagCollectionStore();
        await seedIsarDir(directories, 'dir-1');
        final dataSource = isarDataSource(
          mediaStore: media,
          directoryStore: directories,
          tagStore: tags,
        );

        final rows = <MediaModel>[
          for (var i = 0; i < 600; i++) isarRow('u-$i', 'dir-1'),
        ];
        await dataSource.upsertMedia(rows);

        // Two bounded writes, not one 600-row putAll.
        expect(media.putAllSizes, <int>[500, 100]);
        expect(await dataSource.getMedia(), hasLength(600));
      });

      test('updateMediaTagsBatch writes in bounded batches', () async {
        final media = _PutSizeCounter();
        final directories = InMemoryDirectoryCollectionStore();
        final tags = InMemoryTagCollectionStore();
        await seedIsarDir(directories, 'dir-1');
        final dataSource = isarDataSource(
          mediaStore: media,
          directoryStore: directories,
          tagStore: tags,
        );
        await dataSource.saveMedia(<MediaModel>[
          for (var i = 0; i < 600; i++) isarRow('b-$i', 'dir-1'),
        ]);
        media.putAllSizes.clear();

        final result = await dataSource.updateMediaTagsBatch(
          <String, List<String>>{
            for (var i = 0; i < 600; i++) 'b-$i': const <String>['t-new'],
          },
        );

        expect(result.successfulIds, hasLength(600));
        expect(result.failureReasons, isEmpty);
        expect(media.putAllSizes.every((size) => size <= 500), isTrue);
        expect(media.putAllSizes.fold(0, (sum, size) => sum + size), 600);
        final reread = await media.getByMediaId('b-0');
        expect(reread!.tagIds, <String>['t-new']);
      });

      test('replaceMediaBatch writes in bounded batches', () async {
        final media = _PutSizeCounter();
        final directories = InMemoryDirectoryCollectionStore();
        final tags = InMemoryTagCollectionStore();
        await seedIsarDir(directories, 'dir-1');
        final dataSource = isarDataSource(
          mediaStore: media,
          directoryStore: directories,
          tagStore: tags,
        );

        await dataSource
            .replaceMediaBatch(<({String oldMediaId, MediaModel newMedia})>[
              for (var i = 0; i < 600; i++)
                (oldMediaId: 'old-$i', newMedia: isarRow('new-$i', 'dir-1')),
            ]);

        expect(media.putAllSizes.every((size) => size <= 500), isTrue);
        expect(media.putAllSizes.fold(0, (sum, size) => sum + size), 600);
        expect(await dataSource.getMedia(), hasLength(600));
        expect(await media.getByMediaId('new-0'), isNotNull);
      });

      test(
        'replaceMediaBatch to unoccupied destinations issues bounded occupancy queries',
        () async {
          final native = _NativeQueryCounter();
          final directories = InMemoryDirectoryCollectionStore();
          final tags = InMemoryTagCollectionStore();
          await seedIsarDir(directories, 'dir-1');
          final dataSource = IsarMediaDataSource(
            FakeIsarDatabase(),
            profileId: profile,
            mediaStoreBuilder: (_) => native,
            directoryStoreBuilder: (_) => directories,
            tagStoreBuilder: (_) => tags,
          );
          // One occupied destination exercises the hit path through the
          // same bulk union.
          await native.put(
            isarRow(
              'occupant',
              'dir-1',
            ).copyWith(path: '/root/dir-1/n-0.jpg').toCollection(),
          );

          await dataSource
              .replaceMediaBatch(<({String oldMediaId, MediaModel newMedia})>[
                for (var i = 0; i < 10; i++)
                  (
                    oldMediaId: 'm-$i',
                    newMedia: isarRow(
                      'n-$i',
                      'dir-1',
                      path: '/root/dir-1/n-$i.jpg',
                    ),
                  ),
              ]);

          // One indexed union plus at most one batched filter fallback —
          // never one full-scan probe per unoccupied destination.
          expect(native.getByPathsCalls, 1);
          expect(native.getByPathsFilterCalls, lessThanOrEqualTo(1));
          expect(native.getByPathCalls, 0);
          expect(native.putAllSizes.fold(0, (sum, size) => sum + size), 10);
          expect(await native.getByMediaId('n-9'), isNotNull);
        },
      );

      test('path unions resolve in bounded chunks at the tag bound', () async {
        final native = _NativeQueryCounter();
        final directories = InMemoryDirectoryCollectionStore();
        final tags = InMemoryTagCollectionStore();
        await seedIsarDir(directories, 'dir-1');
        final dataSource = IsarMediaDataSource(
          FakeIsarDatabase(),
          profileId: profile,
          mediaStoreBuilder: (_) => native,
          directoryStoreBuilder: (_) => directories,
          tagStoreBuilder: (_) => tags,
        );

        await dataSource
            .replaceMediaBatch(<({String oldMediaId, MediaModel newMedia})>[
              for (var i = 0; i < 600; i++)
                (
                  oldMediaId: 'p-$i',
                  newMedia: isarRow(
                    'q-$i',
                    'dir-1',
                    path: '/root/dir-1/q-$i.jpg',
                  ),
                ),
            ]);

        // 600 unique paths at 256 per union: three indexed unions plus at
        // most three batched filter fallbacks, never one 600-condition
        // anyOf and never one probe per destination.
        expect(native.getByPathsCalls, 3);
        expect(
          native.getByPathsCallSizes.every(
            (size) => size <= IsarMediaDataSource.tagResolveBatchSize,
          ),
          isTrue,
        );
        expect(
          native.getByPathsCallSizes.fold(0, (sum, size) => sum + size),
          600,
        );
        expect(native.getByPathsFilterCalls, 3);
        expect(
          native.getByPathsFilterCallSizes.every(
            (size) => size <= IsarMediaDataSource.tagResolveBatchSize,
          ),
          isTrue,
        );
        expect(native.getByPathCalls, 0);
        expect(native.putAllSizes.fold(0, (sum, size) => sum + size), 600);
        expect(native.rows, hasLength(600));
        expect(await native.getByMediaId('q-599'), isNotNull);
      });

      test(
        'native path unions stay bounded at the tag bound (real Isar)',
        () async {
          // Same chunking contract as the fake above, now executed on a
          // real core: the counting store is an [IsarMediaCollectionStore],
          // so the data source takes the native bulk path and every query
          // below really runs against Isar.
          final tempDir = await Directory.systemTemp.createTemp(
            'media-native-paths-',
          );
          addTearDown(() async {
            if (await tempDir.exists()) {
              await tempDir.delete(recursive: true);
            }
          });
          final database = IsarDatabase(
            schemas: const <CollectionSchema<dynamic>>[
              DirectoryCollectionSchema,
              MediaCollectionSchema,
              TagCollectionSchema,
            ],
            name: 'native_paths_${DateTime.now().microsecondsSinceEpoch}',
            directoryResolver: () async => tempDir,
          );
          await database.open();
          addTearDown(() async {
            await database.close();
          });
          await database.instance.writeTxn(() async {
            await database.instance.collection<DirectoryCollection>().put(
              DirectoryModel(
                id: 'dir-1',
                path: '/root/dir-1',
                name: 'Directory dir-1',
                profileIds: const <String>[profile],
                lastModified: DateTime.utc(2024, 1, 1),
              ).toCollection(),
            );
          });
          final counting = _NativeChunkCounter(database);
          final dataSource = IsarMediaDataSource(
            database,
            profileId: profile,
            mediaStoreBuilder: (_) => counting,
          );

          await dataSource
              .replaceMediaBatch(<({String oldMediaId, MediaModel newMedia})>[
                for (var i = 0; i < 600; i++)
                  (
                    oldMediaId: 'p-$i',
                    newMedia: isarRow(
                      'q-$i',
                      'dir-1',
                      path: '/root/dir-1/q-$i.jpg',
                    ),
                  ),
              ]);

          // 600 unique paths at 256 per union: three indexed unions through
          // the real `path` index, never one 600-condition anyOf; the
          // batched filter fallback stays chunked too, with no
          // per-destination probes.
          expect(counting.getByPathsCallSizes, hasLength(3));
          expect(
            counting.getByPathsCallSizes.every(
              (size) => size <= IsarMediaDataSource.tagResolveBatchSize,
            ),
            isTrue,
          );
          expect(
            counting.getByPathsCallSizes.fold(0, (sum, size) => sum + size),
            600,
          );
          expect(counting.getByPathsFilterCalls, 3);
          expect(
            counting.getByPathsFilterCallSizes.every(
              (size) => size <= IsarMediaDataSource.tagResolveBatchSize,
            ),
            isTrue,
          );
          expect(
            counting.getByPathsFilterCallSizes.fold(
              0,
              (sum, size) => sum + size,
            ),
            600,
          );
          expect(counting.getByPathCalls, 0);
          // The chunked merge is complete on the real core: every row
          // persisted and readable through the real prod path.
          expect(await dataSource.getMedia(), hasLength(600));
          expect(await counting.getByMediaId('q-599'), isNotNull);
        },
        skip: nativeSkip,
      );

      test('tag ownership union resolves in bounded chunks', () async {
        final tags = _TagCallCounter();
        final directories = InMemoryDirectoryCollectionStore();
        await seedIsarDir(directories, 'dir-1');
        for (var i = 0; i < 600; i++) {
          await tags.put(
            TagModel(
              id: 'pt-$i',
              profileId: 'other-profile',
              name: 'pt-$i',
              color: 0xFF000000,
              createdAt: DateTime.utc(2024, 1, 1),
            ).toCollection(),
          );
        }
        final dataSource = isarDataSource(
          mediaStore: InMemoryMediaCollectionStore(),
          directoryStore: directories,
          tagStore: tags,
        );
        await dataSource.saveMedia(<MediaModel>[
          for (var i = 0; i < 600; i++)
            isarRow('c-$i', 'dir-1', tags: <String>['pt-$i']),
        ]);
        tags.callSizes.clear();

        final result = await dataSource.updateMediaTagsBatch(
          <String, List<String>>{
            for (var i = 0; i < 600; i++) 'c-$i': const <String>['brand-new'],
          },
        );

        expect(result.successfulIds, hasLength(600));
        // 600 ids at 256 per resolve: three bounded lookups, never one
        // 600-condition anyOf.
        expect(tags.callSizes.length, 3);
        expect(
          tags.callSizes.every(
            (size) => size <= IsarMediaDataSource.tagResolveBatchSize,
          ),
          isTrue,
        );
        expect(tags.callSizes.fold(0, (sum, size) => sum + size), 600);
      });

      test(
        'tag batch preserves foreign-owned ids across chunked resolves',
        () async {
          final tags = _TagCallCounter();
          final media = InMemoryMediaCollectionStore();
          final directories = InMemoryDirectoryCollectionStore();
          await seedIsarDir(directories, 'dir-1');
          await tags.put(
            TagModel(
              id: 'foreign-kept',
              profileId: 'other-profile',
              name: 'foreign-kept',
              color: 0xFF000000,
              createdAt: DateTime.utc(2024, 1, 1),
            ).toCollection(),
          );
          final dataSource = isarDataSource(
            mediaStore: media,
            directoryStore: directories,
            tagStore: tags,
          );
          await dataSource.saveMedia(<MediaModel>[
            isarRow('k-1', 'dir-1', tags: const <String>['foreign-kept']),
          ]);

          await dataSource.updateMediaTagsBatch(<String, List<String>>{
            'k-1': const <String>['own-new'],
          });

          final raw = await media.getByMediaId('k-1');
          expect(raw!.tagIds, containsAll(<String>['foreign-kept', 'own-new']));
        },
      );

      test('getByIds aligns nulls and serves the bulk read path', () async {
        final native = _NativeQueryCounter();
        final directories = InMemoryDirectoryCollectionStore();
        final tags = InMemoryTagCollectionStore();
        await seedIsarDir(directories, 'dir-1');
        for (final id in <String>['g-0', 'g-1', 'g-2']) {
          await native.put(isarRow(id, 'dir-1').toCollection());
        }
        final dataSource = IsarMediaDataSource(
          FakeIsarDatabase(),
          profileId: profile,
          mediaStoreBuilder: (_) => native,
          directoryStoreBuilder: (_) => directories,
          tagStoreBuilder: (_) => tags,
        );

        // The primitive aligns with its input, nulls for missing keys.
        final aligned = await native.getByIds(<Id>[
          for (final id in <String>['g-0', 'missing-x', 'g-2'])
            mediaCollectionIdFromMediaId(id),
        ]);
        expect(aligned, hasLength(3));
        expect(aligned[0]?.mediaId, 'g-0');
        expect(aligned[1], isNull);
        expect(aligned[2]?.mediaId, 'g-2');

        // The data source bulk path (probes/deletes) resolves through it:
        // unknown ids are skipped, known ids keep request order.
        final resolved = await dataSource.resolveMediaByIds(<String>[
          'g-0',
          'missing-x',
          'g-2',
        ]);
        expect(resolved.map((model) => model.id).toList(), <String>[
          'g-0',
          'g-2',
        ]);
        expect(native.getByIdsCalls, greaterThan(0));
      });
    });
  });
}

/// Records every [putAll] batch size while delegating to the real in-memory
/// store, so every asserted row is genuinely persisted.
class _PutSizeCounter extends InMemoryMediaCollectionStore {
  final List<int> putAllSizes = <int>[];

  @override
  Future<void> putAll(List<MediaCollection> media) {
    putAllSizes.add(media.length);
    return super.putAll(media);
  }
}

/// Records every tag-lookup argument size.
class _TagCallCounter extends InMemoryTagCollectionStore {
  final List<int> callSizes = <int>[];

  @override
  Future<List<TagCollection>> getByTagIds(List<String> tagIds) {
    callSizes.add(tagIds.length);
    return super.getByTagIds(tagIds);
  }
}

/// Native-path fake: an [IsarMediaCollectionStore] backed by memory so the
/// indexed bulk paths (not just the compatible fallbacks) run for real,
/// with counters proving bounded query counts.
///
/// Bounded-query counts here run against this native-path fake (which is an
/// [IsarMediaCollectionStore], so the data source takes the native bulk
/// path), not against real Isar: real-Isar round-trips live in
/// `isar_query_integration_test.dart` behind a native-core gate
/// (`native Isar core unavailable ...` skip). The fake proves the chunking
/// contract (every union carries at most [IsarMediaDataSource.tagResolveBatchSize]
/// conditions); the integration suite proves the same queries execute on a
/// real core.
class _NativeQueryCounter extends IsarMediaCollectionStore {
  _NativeQueryCounter() : super(FakeIsarDatabase());

  final Map<String, MediaCollection> rows = <String, MediaCollection>{};
  int getByPathsCalls = 0;
  int getByPathsFilterCalls = 0;
  int getByPathCalls = 0;
  int getByIdsCalls = 0;
  final List<int> putAllSizes = <int>[];
  final List<int> getByPathsCallSizes = <int>[];
  final List<int> getByPathsFilterCallSizes = <int>[];

  @override
  Future<List<MediaCollection?>> getByIds(List<Id> ids) async {
    getByIdsCalls += 1;
    final byId = <Id, MediaCollection>{
      for (final row in rows.values)
        mediaCollectionIdFromMediaId(row.mediaId): row,
    };
    return <MediaCollection?>[
      for (final id in ids) byId[id] == null ? null : _clone(byId[id]!),
    ];
  }

  @override
  Future<List<MediaCollection>> getByPaths(List<String> paths) async {
    getByPathsCalls += 1;
    getByPathsCallSizes.add(paths.length);
    final wanted = <String>{for (final path in paths) path.toLowerCase()};
    return <MediaCollection>[
      for (final row in rows.values)
        if (wanted.contains(row.path.toLowerCase())) _clone(row),
    ];
  }

  @override
  Future<List<MediaCollection>> getByPathsFilter(List<String> paths) async {
    getByPathsFilterCalls += 1;
    getByPathsFilterCallSizes.add(paths.length);
    final wanted = <String>{for (final path in paths) path.toLowerCase()};
    return <MediaCollection>[
      for (final row in rows.values)
        if (wanted.contains(row.path.toLowerCase())) _clone(row),
    ];
  }

  @override
  Future<MediaCollection?> getByPath(String path) async {
    getByPathCalls += 1;
    for (final row in rows.values) {
      if (row.path.toLowerCase() == path.toLowerCase()) {
        return _clone(row);
      }
    }
    return null;
  }

  @override
  Future<MediaCollection?> getByMediaId(String mediaId) async {
    final row = rows[mediaId];
    return row == null ? null : _clone(row);
  }

  @override
  Future<void> put(MediaCollection media) async {
    // Mirror the unique-path `replace: true` contract.
    rows.removeWhere(
      (mediaId, existing) =>
          mediaId != media.mediaId &&
          existing.path.toLowerCase() == media.path.toLowerCase(),
    );
    rows[media.mediaId] = _clone(media);
  }

  @override
  Future<void> putAll(List<MediaCollection> media) async {
    putAllSizes.add(media.length);
    for (final row in media) {
      await put(row);
    }
  }

  @override
  Future<void> deleteByIds(List<Id> ids) async {
    rows.removeWhere(
      (key, _) => ids.contains(mediaCollectionIdFromMediaId(key)),
    );
  }

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) => action();

  MediaCollection _clone(MediaCollection media) {
    final clone = media.toModel().toCollection();
    clone.directory.value = media.directory.value;
    return clone;
  }
}

/// Counting native store: an [IsarMediaCollectionStore] subclass, so the
/// data source takes the native bulk path against real Isar while the test
/// observes every path-union size.
class _NativeChunkCounter extends IsarMediaCollectionStore {
  _NativeChunkCounter(super.database);

  final List<int> getByPathsCallSizes = <int>[];
  final List<int> getByPathsFilterCallSizes = <int>[];
  int getByPathsFilterCalls = 0;
  int getByPathCalls = 0;

  @override
  Future<List<MediaCollection>> getByPaths(List<String> paths) {
    getByPathsCallSizes.add(paths.length);
    return super.getByPaths(paths);
  }

  @override
  Future<List<MediaCollection>> getByPathsFilter(List<String> paths) {
    getByPathsFilterCalls += 1;
    getByPathsFilterCallSizes.add(paths.length);
    return super.getByPathsFilter(paths);
  }

  @override
  Future<MediaCollection?> getByPath(String path) {
    getByPathCalls += 1;
    return super.getByPath(path);
  }
}

/// Locates a native Isar core library: the Flutter ephemeral symlink first
/// (the layout every other native test in this repo probes), then the
/// pub-cache copy so the gated tests run on checkouts without a macOS
/// build. Null when neither exists, in which case native-gated tests skip
/// with the probed locations as evidence. Twin of the probes in
/// isar_query_integration_test.dart and tagging's real_isar_test_support.dart:
/// keep all three in sync when layouts change.
String? _nativeIsarCorePath() {
  const String symlink =
      'macos/Flutter/ephemeral/.symlinks/plugins/'
      'isar_flutter_libs/macos/libisar.dylib';
  final File linked = File(symlink);
  if (linked.existsSync()) {
    return linked.absolute.path;
  }
  final String? pubCache = Platform.environment['PUB_CACHE'];
  final String home = Platform.environment['HOME'] ?? '';
  final List<String> roots = <String>[
    if (pubCache != null && pubCache.isNotEmpty) '$pubCache/hosted/pub.dev',
    if (home.isNotEmpty) '$home/.pub-cache/hosted/pub.dev',
  ];
  final List<File> found = <File>[];
  for (final String root in roots) {
    final Directory hosted = Directory(root);
    if (!hosted.existsSync()) {
      continue;
    }
    for (final FileSystemEntity entity in hosted.listSync()) {
      if (entity is! Directory) {
        continue;
      }
      if (!p.basename(entity.path).startsWith('isar_flutter_libs-')) {
        continue;
      }
      final File candidate = File('${entity.path}/macos/libisar.dylib');
      if (candidate.existsSync()) {
        found.add(candidate);
      }
    }
  }
  if (found.isEmpty) {
    return null;
  }
  found.sort((File a, File b) => a.path.compareTo(b.path));
  return found.last.path;
}
