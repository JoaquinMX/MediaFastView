import 'dart:convert';

import 'package:isar/isar.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../../../core/error/app_error.dart';
import '../../../../core/services/isar_database.dart';
import '../../../../core/services/logging_service.dart';
import '../../../../core/utils/batch_update_result.dart';
import '../../../tagging/data/isar/isar_tag_data_source.dart';
import '../../../tagging/data/isar/tag_collection.dart';
import '../../domain/entities/media_entity.dart';
import '../../domain/entities/media_query.dart';
import '../../domain/repositories/paged_media_repository.dart';
import '../models/media_model.dart';
import 'isar_directory_data_source.dart';
import 'directory_collection.dart';
import 'isar_media_query.dart';
import 'media_collection.dart';
import 'package:media_fast_view/shared/utils/directory_id_utils.dart';

/// Signature for building a [MediaCollectionStore] bound to the shared
/// [IsarDatabase] instance. Tests inject in-memory implementations via this
/// hook to avoid touching disk.
typedef MediaCollectionStoreBuilder =
    MediaCollectionStore Function(IsarDatabase database);

/// Data source that persists media records using Isar.
///
/// The implementation keeps parity with the
/// [SharedPreferencesMediaDataSource] API to ease incremental migration across
/// repositories and use cases. It leverages [DirectoryCollectionStore] to
/// attach link relationships while storing media records.
class IsarMediaDataSource {
  IsarMediaDataSource(
    this._database, {
    required this.profileId,
    MediaCollectionStoreBuilder? mediaStoreBuilder,
    DirectoryCollectionStoreBuilder? directoryStoreBuilder,
    TagCollectionStoreBuilder? tagStoreBuilder,
  }) : _mediaStoreBuilder = mediaStoreBuilder ?? _defaultMediaStoreBuilder,
       _directoryStoreBuilder =
           directoryStoreBuilder ?? _defaultDirectoryStoreBuilder,
       _tagStoreBuilder = tagStoreBuilder ?? _defaultTagStoreBuilder;

  final IsarDatabase _database;

  /// The profile whose media and tag assignments this data source serves.
  ///
  /// Media rows themselves are not owned by a profile — they are a scan cache
  /// hanging off shared directories. What the profile scopes is which of them
  /// are *visible* (those under its directories) and which tag ids on them are
  /// *its own*.
  final String profileId;

  final MediaCollectionStoreBuilder _mediaStoreBuilder;
  final DirectoryCollectionStoreBuilder _directoryStoreBuilder;
  final TagCollectionStoreBuilder _tagStoreBuilder;

  late final MediaCollectionStore _mediaStore = _mediaStoreBuilder(_database);
  late final DirectoryCollectionStore _directoryStore = _directoryStoreBuilder(
    _database,
  );
  late final TagCollectionStore _tagStore = _tagStoreBuilder(_database);

  /// Monotonic generation of the cached media state. Every mutation bumps
  /// it; query pages carry the generation they were selected from.
  int _generation = 0;

  /// Maximum rows persisted per write transaction by [saveMedia]/[addMedia].
  ///
  /// Keeps any single transaction bounded no matter how large the incoming
  /// list is; small refreshes (the common case) still complete in one write.
  /// Visible for tests asserting batch boundaries.
  static const int writeBatchSize = 500;

  /// Maximum tag ids resolved per tag lookup. Bounds the `anyOf` condition
  /// count in [_resolveTags] no matter how large the incoming ownership
  /// union is (tag batches can carry tens of thousands of ids); chunks are
  /// merged back into one resolved set. Visible for tests asserting
  /// bounded condition sizes.
  static const int tagResolveBatchSize = 256;

  final IsarMediaQuery _queryExecutor = const IsarMediaQuery();

  /// Current cache generation. Mainly for tests asserting that writes move
  /// pages to a new generation.
  int get generation => _generation;

  /// Loads the media under this profile's directories.
  ///
  /// Scoped here rather than at each caller: every consumer of this — the Tags
  /// tab's sections, the tag filters, the media queries — wants the active
  /// profile's library, and an unscoped read would surface another profile's
  /// media inside it.
  Future<List<MediaModel>> getMedia() async {
    await _ensureReady();
    final startTime = DateTime.now();
    try {
      final directories = await _directoryStore.getByProfileId(profileId);
      if (directories.isEmpty) {
        return const <MediaModel>[];
      }

      // Matched on path rather than `directoryId`. A media row's `directoryId`
      // is meant to be its library root, but the transfer paths set it to the
      // destination folder, which can be a subdirectory of one — so an id
      // comparison would hide media that is plainly inside this profile.
      final roots = directories
          .map((directory) => directory.path)
          .toList(growable: false);
      final collections = await _mediaStore.getAll();
      final scoped = collections
          .where((collection) => _isUnderRoots(collection.path, roots))
          .toList(growable: false);
      final models = await _toScopedModels(scoped);

      final totalTime = DateTime.now().difference(startTime);
      LoggingService.instance.info(
        'Loaded ${models.length} media items from Isar in '
        '${totalTime.inMilliseconds}ms',
      );
      return models;
    } catch (error, stackTrace) {
      final totalTime = DateTime.now().difference(startTime);
      LoggingService.instance.error(
        'Failed to load media after ${totalTime.inMilliseconds}ms: $error',
      );
      Error.throwWithStackTrace(
        PersistenceError('Failed to load media: $error'),
        stackTrace,
      );
    }
  }

  /// Persists [media] replacing any existing records, in bounded write
  /// batches so a large import never holds one giant transaction open.
  ///
  /// The common case (at most [writeBatchSize] rows) completes in a single
  /// write transaction that clears and re-writes atomically, so a failure
  /// leaves the previous cache untouched. Larger imports clear in the first
  /// batch's transaction and then append batch by batch: a mid-import failure
  /// after batch 0 leaves an emptied-partially-refilled cache and surfaces a
  /// loud [PersistenceError]; callers must treat that error as "cache may be
  /// partial, re-run the refresh" rather than as a silent no-op.
  Future<void> saveMedia(List<MediaModel> media) async {
    await _executeSafely(() async {
      final collections = await _mapModels(media);
      if (collections.length <= writeBatchSize) {
        await _mediaStore.writeTxn(() async {
          await _mediaStore.clear();
          if (collections.isNotEmpty) {
            await _mediaStore.putAll(collections);
          }
        });
        return;
      }
      for (var index = 0; index < collections.length; index += writeBatchSize) {
        final end = (index + writeBatchSize).clamp(0, collections.length);
        final batch = collections.sublist(index, end);
        await _mediaStore.writeTxn(() async {
          if (index == 0) {
            await _mediaStore.clear();
          }
          if (batch.isNotEmpty) {
            await _mediaStore.putAll(batch);
          }
        });
      }
    }, 'Failed to save media');
    _bumpGeneration();
  }

  /// Upserts the provided [media] while keeping unmatched entries intact.
  ///
  /// Writes in batches of at most [writeBatchSize] rows so a library-scale
  /// upsert never holds one giant transaction open.
  ///
  /// Exceptional-path atomicity trade-off (matches [saveMedia]): chunking
  /// splits one logical upsert into N per-batch transactions. A mid-loop
  /// throw (fatal I/O) therefore leaves a partial store plus a stale
  /// generation — callers must treat the surfaced [PersistenceError] as
  /// "cache may be partial, re-run the refresh", never as a silent no-op.
  /// No behavior change.
  Future<void> upsertMedia(List<MediaModel> media) async {
    var wrote = false;
    await _executeSafely(() async {
      final collections = await _mapModels(media);
      if (collections.isEmpty) {
        return;
      }
      for (var index = 0; index < collections.length; index += writeBatchSize) {
        final end = (index + writeBatchSize).clamp(0, collections.length);
        final batch = collections.sublist(index, end);
        await _mediaStore.writeTxn(() async {
          await _mediaStore.putAll(batch);
        });
      }
      wrote = true;
    }, 'Failed to upsert media');
    if (wrote) {
      _bumpGeneration();
    }
  }

  /// Retrieves media belonging to [directoryId].
  Future<List<MediaModel>> getMediaForDirectory(String directoryId) async {
    await _ensureReady();
    LoggingService.instance.debug(
      'getMediaForDirectory called with directoryId: $directoryId',
    );
    try {
      final collections = await _mediaStore.getByDirectoryId(directoryId);
      LoggingService.instance.debug(
        'filtered media has ${collections.length} items for directoryId: '
        '$directoryId',
      );
      return _toScopedModels(collections);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PersistenceError('Failed to load media for directory: $error'),
        stackTrace,
      );
    }
  }

  /// Resolves a single media id through its primary key — never by loading
  /// the whole profile library.
  ///
  /// Returns null for unknown ids and for rows outside this profile's
  /// directories (same visibility rule as [getMedia]). Tags are scoped to
  /// this profile, hiding foreign profiles' assignments.
  Future<MediaModel?> getMediaById(String mediaId) async {
    await _ensureReady();
    try {
      final collection = await _mediaStore.getByMediaId(mediaId);
      if (collection == null) {
        return null;
      }
      if (!await _isVisiblePath(collection.path)) {
        return null;
      }
      final scoped = await _toScopedModels(<MediaCollection>[collection]);
      return scoped.isEmpty ? null : scoped.first;
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PersistenceError('Failed to load media $mediaId: $error'),
        stackTrace,
      );
    }
  }

  /// Resolves up to [PagedMediaRepository.maxResolvedIds] media ids through
  /// bounded primary-key lookups.
  ///
  /// Throws [ArgumentError] beyond the bound. Unknown ids are skipped and
  /// rows invisible to this profile resolve to nothing.
  Future<List<MediaModel>> resolveMediaByIds(List<String> mediaIds) async {
    if (mediaIds.length > PagedMediaRepository.maxResolvedIds) {
      throw ArgumentError.value(
        mediaIds.length,
        'mediaIds',
        'Resolving media ids is bounded to '
            '${PagedMediaRepository.maxResolvedIds} per call',
      );
    }
    if (mediaIds.isEmpty) {
      return const <MediaModel>[];
    }
    await _ensureReady();
    try {
      final roots = await _profileRoots();
      if (roots.isEmpty) {
        return const <MediaModel>[];
      }
      // First-occurrence order: duplicates collapse to their first slot.
      final orderedUnique = <String>[];
      final seen = <String>{};
      for (final mediaId in mediaIds) {
        if (seen.add(mediaId)) {
          orderedUnique.add(mediaId);
        }
      }
      final rowsById = await _getRowsByMediaIds(orderedUnique);
      final found = <MediaCollection>[];
      for (final mediaId in orderedUnique) {
        final collection = rowsById[mediaId];
        if (collection != null && _isUnderRoots(collection.path, roots)) {
          found.add(collection);
        }
      }
      return await _toScopedModels(found);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PersistenceError('Failed to resolve media ids: $error'),
        stackTrace,
      );
    }
  }

  /// Selects one page of [query] with global ordering applied before the
  /// page slice.
  ///
  /// Single-directory queries without computed predicates run through indexed
  /// fetches plus the shared in-memory canonical ordering; everything else
  /// streams bounded candidate chunks and selects matches with the shared
  /// executor, accumulating at most
  /// [PagedMediaRepository.maxGeneralCandidates] of them.
  ///
  /// Filtered and whole-library queries are cap-bounded by contract: the cap
  /// only bites when the query itself matches more than the cap allows, in
  /// which case the page reports [MediaPage.isTruncated] and
  /// [MediaPage.totalCount] covers the evaluated window — a partial answer
  /// with an explicit signal, never a silent truncation. Selective queries
  /// stay exact no matter how large the library is.
  ///
  /// Pages carry the generation observed when the query *started*. A write
  /// that lands mid-query bumps the live generation; the returned page still
  /// reports the snapshot it was selected from, and the next query observes
  /// the new generation.
  ///
  /// Every page costs one query: nothing is retained between calls, so a
  /// repeated query re-fetches and re-sorts rather than consulting a cache.
  Future<MediaPage> queryMediaPage(MediaQuery query) async {
    // Captured before the first await: anything that bumps [_generation]
    // afterwards belongs to the next snapshot, not this page.
    final startGeneration = _generation;
    await _ensureReady();
    if (query.pageIndex < 0) {
      throw ArgumentError.value(
        query.pageIndex,
        'pageIndex',
        'Page index must be zero or greater',
      );
    }
    final pageSize = query.pageSize.clamp(1, MediaQuery.maxPageSize);
    try {
      final native = await _queryNativePage(query, pageSize, startGeneration);
      if (native != null) {
        return native;
      }
      // Visibility matches [getMedia]: only rows living under this profile's
      // directories are selectable, no matter which id scope was asked for.
      final roots = await _profileRoots();
      final cap = PagedMediaRepository.maxGeneralCandidates;
      final matches = <MediaModel>[];
      var truncated = false;
      await for (final chunk in _candidateChunks(query)) {
        final visible =
            chunk
                .where((row) => _isUnderRoots(row.path, roots))
                .toList(growable: false);
        if (visible.isEmpty) {
          continue;
        }
        final scoped = await _toScopedModels(visible);
        for (final model in _queryExecutor.filter(scoped, query)) {
          if (matches.length >= cap) {
            truncated = true;
            break;
          }
          matches.add(model);
        }
        if (truncated) {
          break;
        }
      }
      final ordered = <MediaModel>[...matches];
      _queryExecutor.sortOrdered(ordered, query);
      final page = _queryExecutor.slicePage(
        ordered,
        query.copyWith(pageSize: pageSize),
      );
      return MediaPage(
        items: <MediaEntity>[for (final model in page) _modelToEntity(model)],
        totalCount: ordered.length,
        pageIndex: query.pageIndex,
        pageSize: pageSize,
        generation: startGeneration,
        isTruncated: truncated,
      );
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PersistenceError('Failed to query media: $error'),
        stackTrace,
      );
    }
  }

  /// Counts the rows matching [query] across all pages.
  ///
  /// Exact, not capped: the count walks [streamMediaBatches] in bounded
  /// batches and applies the shared executor filter per batch, so a
  /// >5000-row filtered result reports its true size with bounded memory.
  /// More expensive than a single page read (O(library)), but never presents
  /// the [PagedMediaRepository.maxGeneralCandidates] evaluation window as an
  /// exact total.
  Future<int> countMedia(MediaQuery query) async {
    var counted = 0;
    await for (final batch in streamMediaBatches()) {
      counted += _queryExecutor.filter(batch, query).length;
    }
    return counted;
  }

  /// Streams this profile's visible media in bounded batches.
  ///
  /// Backed by a primary-key cursor with [batchSize] rows per batch when the
  /// native store is in use (never a retained full mirror); other stores
  /// fall back to chunking one fetch. Used by count/prune work so a large
  /// library never has to sit fully materialized in memory twice.
  Stream<List<MediaModel>> streamMediaBatches({int batchSize = 256}) async* {
    await _ensureReady();
    final size = batchSize.clamp(1, 1000);
    final store = _mediaStore;
    if (store is! IsarMediaCollectionStore) {
      final roots = await _profileRoots();
      final all = await store.getAll();
      final visible = all
          .where((row) => _isUnderRoots(row.path, roots))
          .toList(growable: false);
      for (var index = 0; index < visible.length; index += size) {
        final end = (index + size).clamp(0, visible.length);
        yield await _toScopedModels(visible.sublist(index, end));
      }
      return;
    }
    final roots = await _profileRoots();
    int? cursor;
    while (true) {
      final rows = await store.fetchIdOrdered(afterId: cursor, limit: size);
      if (rows.isEmpty) {
        return;
      }
      cursor = rows.last.id;
      final visible = rows
          .where((row) => _isUnderRoots(row.path, roots))
          .toList(growable: false);
      if (visible.isNotEmpty) {
        yield await _toScopedModels(visible);
      }
      if (rows.length < size) {
        return;
      }
    }
  }

  /// Native predicate/limit path for single-directory queries.
  ///
  /// Returns null when [query] needs computed predicates or when the
  /// directory holds more than [PagedMediaRepository.maxGeneralCandidates]
  /// rows, so the caller falls back to the general path (which reports the
  /// cap through [MediaPage.isTruncated] instead of truncating silently).
  /// The [startGeneration] snapshot captured at query start is threaded
  /// through so every return path reports one consistent generation.
  Future<MediaPage?> _queryNativePage(
    MediaQuery query,
    int pageSize,
    int startGeneration,
  ) async {
    final store = _mediaStore;
    if (store is! IsarMediaCollectionStore ||
        !IsarMediaQuery.isNativeFriendly(query)) {
      return null;
    }
    final directoryId = query.directoryIds.single;
    final directory = await _directoryStore.getByDirectoryId(directoryId);
    if (directory == null || !directory.profileIds.contains(profileId)) {
      return MediaPage(
        items: const <MediaEntity>[],
        totalCount: 0,
        pageIndex: query.pageIndex,
        pageSize: pageSize,
        generation: startGeneration,
      );
    }
    final total = await store.countByDirectoryId(directoryId);
    if (total > PagedMediaRepository.maxGeneralCandidates) {
      // Too large for the bounded native window: the general path evaluates
      // the same cap but reports it through MediaPage.isTruncated.
      return null;
    }
    final roots = await _profileRoots();
    // Visibility is applied BEFORE slicing: the native index is keyed by
    // directory id while visibility is path containment, and transfer rows
    // can carry this directory's id while living outside every root. Slicing
    // the unfiltered index first would spend page slots on invisible rows,
    // so the filtered general path and the native path would disagree on
    // both items and totalCount whenever invisible rows interleave. Fetch
    // the bounded directory (callers pre-checked the candidate cap), filter,
    // then sort and slice — the same filter-then-sort-then-slice order the
    // general path uses.
    final allRows = await store.getByDirectoryId(directoryId);
    final visible = allRows
        .where((row) => _isUnderRoots(row.path, roots))
        .toList(growable: false);
    final scoped = await _toScopedModels(visible);
    final ordered = <MediaModel>[...scoped];
    _queryExecutor.sortOrdered(ordered, query);
    final page = _queryExecutor.slicePage(
      ordered,
      query.copyWith(pageSize: pageSize),
    );
    return MediaPage(
      items: <MediaEntity>[for (final model in page) _modelToEntity(model)],
      totalCount: ordered.length,
      pageIndex: query.pageIndex,
      pageSize: pageSize,
      generation: startGeneration,
    );
  }

  /// Streams candidate rows for [query] in bounded chunks.
  ///
  /// Nothing on the general path materializes an unbounded mirror of the
  /// library: per-directory scopes page through the `directoryId` index in
  /// bounded fetches (deduplicated across scopes), and the whole-library
  /// scope walks the primary-key cursor — or chunks one fetch when the store
  /// cannot cursor. Callers filter each chunk and keep only the bounded
  /// match window, so peak memory stays O(chunk + cap) however large the
  /// library is.
  Stream<List<MediaCollection>> _candidateChunks(MediaQuery query) async* {
    const int chunkSize = 256;
    if (query.directoryIds.isNotEmpty) {
      final seen = <String>{};
      final store = _mediaStore;
      for (final directoryId in query.directoryIds.toSet()) {
        if (store is IsarMediaCollectionStore) {
          var offset = 0;
          while (true) {
            final rows = await store.fetchByDirectoryId(
              directoryId,
              offset: offset,
              limit: chunkSize,
            );
            if (rows.isEmpty) {
              break;
            }
            offset += rows.length;
            final fresh =
                rows.where((row) => seen.add(row.mediaId)).toList();
            if (fresh.isNotEmpty) {
              yield fresh;
            }
            if (rows.length < chunkSize) {
              break;
            }
          }
        } else {
          final rows = await store.getByDirectoryId(directoryId);
          for (var index = 0; index < rows.length; index += chunkSize) {
            final end = (index + chunkSize).clamp(0, rows.length);
            final fresh =
                rows
                    .sublist(index, end)
                    .where((row) => seen.add(row.mediaId))
                    .toList();
            if (fresh.isNotEmpty) {
              yield fresh;
            }
          }
        }
      }
      return;
    }
    final store = _mediaStore;
    if (store is IsarMediaCollectionStore) {
      int? cursor;
      while (true) {
        final rows = await store.fetchIdOrdered(
          afterId: cursor,
          limit: chunkSize,
        );
        if (rows.isEmpty) {
          return;
        }
        cursor = rows.last.id;
        yield rows;
        if (rows.length < chunkSize) {
          return;
        }
      }
    }
    final all = await _mediaStore.getAll();
    for (var index = 0; index < all.length; index += chunkSize) {
      final end = (index + chunkSize).clamp(0, all.length);
      yield all.sublist(index, end);
    }
  }

  /// This profile's directory roots, used for visibility checks.
  Future<List<String>> _profileRoots() async {
    final directories = await _directoryStore.getByProfileId(profileId);
    return <String>[for (final directory in directories) directory.path];
  }

  Future<bool> _isVisiblePath(String path) async {
    final roots = await _profileRoots();
    return _isUnderRoots(path, roots);
  }

  /// Visibility rule shared by every path-based read: a row is visible when
  /// it lives at a profile root or anywhere beneath one. The equality arm
  /// matters — a row stored exactly at its root must not vanish.
  bool _isUnderRoots(String path, List<String> roots) {
    for (final root in roots) {
      if (p.equals(path, root) || p.isWithin(root, path)) {
        return true;
      }
    }
    return false;
  }

  MediaEntity _modelToEntity(MediaModel model) {
    return MediaEntity(
      id: model.id,
      path: model.path,
      name: model.name,
      type: model.type,
      size: model.size,
      lastModified: model.lastModified,
      tagIds: model.tagIds,
      directoryId: model.directoryId,
      bookmarkData: model.bookmarkData,
    );
  }

  void _bumpGeneration() {
    _generation += 1;
  }

  /// Adds new media records to the store, in bounded write batches.
  Future<void> addMedia(List<MediaModel> mediaItems) async {
    var added = false;
    await _executeSafely(() async {
      final collections = await _mapModels(mediaItems);
      if (collections.isEmpty) {
        return;
      }
      for (var index = 0; index < collections.length; index += writeBatchSize) {
        final end = (index + writeBatchSize).clamp(0, collections.length);
        final batch = collections.sublist(index, end);
        await _mediaStore.writeTxn(() async {
          await _mediaStore.putAll(batch);
        });
      }
      added = true;
    }, 'Failed to add media');
    if (added) {
      _bumpGeneration();
    }
  }

  /// Replaces this profile's tag set for the media entry identified by [mediaId].
  ///
  /// Merges rather than replaces: media under a directory shared with another
  /// profile also carries that profile's tag ids, and a straight overwrite would
  /// silently delete them.
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) async {
    var updated = false;
    await _executeSafely(() async {
      await _mediaStore.writeTxn(() async {
        final existing = await _mediaStore.getByMediaId(mediaId);
        if (existing == null) {
          return;
        }
        existing.tagIds = await _mergeTagIds(
          persisted: existing.tagIds,
          incoming: tagIds,
        );
        await _mediaStore.put(existing);
        updated = true;
      });
    }, 'Failed to update media tags');
    if (updated) {
      _bumpGeneration();
    }
  }

  /// Updates tags for multiple media entries without rewriting the entire
  /// collection. Returns a [BatchUpdateResult] describing successes/failures.
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) async {
    if (mediaTags.isEmpty) {
      return BatchUpdateResult.empty;
    }

    await _ensureReady();

    try {
      // Bulk read the requested rows first (primary keys in bounded chunks
      // for native stores, one mirrored fetch for compatible stores), then
      // resolve tag ownership for the union once instead of once per row.
      final keys = mediaTags.keys.toList(growable: false);
      final rowsById = await _getRowsByMediaIds(keys);
      final persistedUnion = <String>{};
      for (final key in keys) {
        final row = rowsById[key];
        if (row != null) {
          persistedUnion.addAll(row.tagIds);
        }
      }
      final foreign = await _foreignTagIds(persistedUnion);

      final successes = <String>[];
      final failures = <String, String>{};
      final updatedCollections = <MediaCollection>[];

      for (final entry in mediaTags.entries) {
        final collection = rowsById[entry.key];
        if (collection == null) {
          failures[entry.key] = 'Media not found';
          continue;
        }

        collection.tagIds = _mergeWithForeign(
          persisted: collection.tagIds,
          incoming: entry.value,
          foreign: foreign,
        );
        updatedCollections.add(collection);
        successes.add(entry.key);
      }

      if (updatedCollections.isNotEmpty) {
        // One transaction for atomicity, but the writes themselves stay
        // bounded: each putAll carries at most [writeBatchSize] rows no
        // matter how large the tag batch is.
        await _mediaStore.writeTxn(() async {
          for (
            var index = 0;
            index < updatedCollections.length;
            index += writeBatchSize
          ) {
            final end = (index + writeBatchSize).clamp(
              0,
              updatedCollections.length,
            );
            await _mediaStore.putAll(updatedCollections.sublist(index, end));
          }
        });
        _bumpGeneration();
      }

      return BatchUpdateResult(
        successfulIds: successes,
        failureReasons: failures,
      );
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PersistenceError('Failed to update media tags: $error'),
        stackTrace,
      );
    }
  }

  /// Removes the records for [mediaIds]. Ids with no record are ignored.
  ///
  /// Deleting a file has to purge its row explicitly. Nothing rescans a
  /// directory after an operation any more, so a row left behind would linger
  /// indefinitely — still counted by the directory badges, still matched by tag
  /// filters, still listed on the tags screen.
  ///
  /// The generation only moves when at least one row was actually removed:
  /// pruning an already-absent id is a no-op and must not invalidate paged
  /// windows.
  Future<void> removeMediaByIds(List<String> mediaIds) async {
    if (mediaIds.isEmpty) {
      return;
    }

    var removedAny = false;
    await _executeSafely(() async {
      final ids = mediaIds
          .map(mediaCollectionIdFromMediaId)
          .toList(growable: false);
      final uniqueIds = ids.toSet().toList(growable: false);
      final store = _mediaStore;
      if (store is IsarMediaCollectionStore) {
        // Native deletion reports how many rows vanished, so no existence
        // probe is needed to keep a delete of nothing generation-neutral.
        var deleted = 0;
        await store.writeTxn(() async {
          deleted = await store.deleteByIdsReturningCount(uniqueIds);
        });
        removedAny = deleted > 0;
        return;
      }
      // Compatible fallback: one mirrored read finds the existing keys so a
      // delete of nothing stays generation-neutral without per-row probes.
      final wanted = uniqueIds.toSet();
      final all = await store.getAll();
      final existing = <Id>[
        for (final row in all)
          if (wanted.contains(row.id)) row.id,
      ];
      if (existing.isEmpty) {
        return;
      }
      await store.writeTxn(() async {
        await store.deleteByIds(existing);
      });
      removedAny = true;
    }, 'Failed to remove media by id');
    if (removedAny) {
      _bumpGeneration();
    }
  }

  /// Atomically replaces the cached rows of [directoryId] with [mergedModels].
  ///
  /// This is the write side of a directory refresh: the caller already merged
  /// surviving tags onto the scan result. The common case (at most
  /// [writeBatchSize] rows) completes in a single write transaction that
  /// deletes stale rows and writes the merged set together, so a failure
  /// leaves the previous cache untouched. Larger refreshes cannot hold one
  /// transaction open: new rows are written first in bounded batches and
  /// stale rows are deleted afterwards, so a mid-refresh failure leaves the
  /// old rows plus a prefix of the new ones — never a hole where deleted
  /// rows vanish before their replacements land with their merged tags.
  /// Callers must treat any thrown [PersistenceError] as "cache may be
  /// partial, re-run the refresh" rather than as a silent no-op.
  Future<void> replaceDirectoryCache(
    String directoryId,
    List<MediaModel> mergedModels,
  ) async {
    await _executeSafely(() async {
      final collections = await _mapModels(mergedModels);
      if (collections.length <= writeBatchSize) {
        final existing = await _mediaStore.getByDirectoryId(directoryId);
        final staleIds = <Id>[
          for (final row in existing) row.id,
        ];
        await _mediaStore.writeTxn(() async {
          if (staleIds.isNotEmpty) {
            await _mediaStore.deleteByIds(staleIds);
          }
          if (collections.isNotEmpty) {
            await _mediaStore.putAll(collections);
          }
        });
        return;
      }
      // Multi-batch: new rows first, stale rows after. Snapshot the ids that
      // predate the refresh so the trailing delete removes only rows the
      // scan did not re-confirm (old id set minus new id set).
      final before = await _mediaStore.getByDirectoryId(directoryId);
      final beforeIds = <Id>{for (final row in before) row.id};
      for (var index = 0; index < collections.length; index += writeBatchSize) {
        final end = (index + writeBatchSize).clamp(0, collections.length);
        final batch = collections.sublist(index, end);
        await _mediaStore.writeTxn(() async {
          await _mediaStore.putAll(batch);
        });
      }
      final freshIds = <Id>{for (final row in collections) row.id};
      final staleIds = <Id>[
        for (final id in beforeIds)
          if (!freshIds.contains(id)) id,
      ];
      if (staleIds.isNotEmpty) {
        await _mediaStore.writeTxn(() async {
          await _mediaStore.deleteByIds(staleIds);
        });
      }
    }, 'Failed to replace directory cache');
    _bumpGeneration();
  }

  /// Removes every media record associated with [directoryId].
  Future<void> removeMediaForDirectory(String directoryId) async {
    await _executeSafely(() async {
      final collections = await _mediaStore.getByDirectoryId(directoryId);
      if (collections.isEmpty) {
        return;
      }
      await _mediaStore.writeTxn(() async {
        final ids = collections.map<Id>((collection) => collection.id).toList();
        await _mediaStore.deleteByIds(ids);
      });
      _bumpGeneration();
    }, 'Failed to remove media for directory');
  }

  /// Rewrites media entries that reference [legacyDirectoryId] so that they now
  /// point at [stableDirectoryId].
  Future<void> migrateDirectoryId(
    String legacyDirectoryId,
    String stableDirectoryId,
  ) async {
    if (legacyDirectoryId == stableDirectoryId) {
      return;
    }

    await _executeSafely(() async {
      final store = _mediaStore;
      if (store is IsarMediaCollectionStore) {
        final stableDirectory = await _directoryStore.getByDirectoryId(
          stableDirectoryId,
        );
        // Drain the legacy bucket by repeatedly rewriting its first 256 rows.
        // Each batch leaves the index bucket, so the next first-256 read
        // makes progress with no offset and no skipped rows.
        while (true) {
          final page = await store.fetchFirstByDirectoryId(
            legacyDirectoryId,
            limit: 256,
          );
          if (page.isEmpty) {
            return;
          }
          await store.writeTxn(() async {
            for (final collection in page) {
              collection.directoryId = stableDirectoryId;
              collection.directory.value = stableDirectory;
            }
            await store.putAll(page);
          });
          if (page.length < 256) {
            return;
          }
        }
      }
      final legacyCollections = await _mediaStore.getByDirectoryId(
        legacyDirectoryId,
      );
      if (legacyCollections.isEmpty) {
        return;
      }

      final stableDirectory = await _directoryStore.getByDirectoryId(
        stableDirectoryId,
      );

      await _mediaStore.writeTxn(() async {
        for (final collection in legacyCollections) {
          collection.directoryId = stableDirectoryId;
          collection.directory.value = stableDirectory;
        }
        await _mediaStore.putAll(legacyCollections);
      });
    }, 'Failed to migrate media directory references');
    _bumpGeneration();
  }

  /// Moves the record for [mediaId] to a new location, keeping its identity.
  ///
  /// Used when a transfer left the media id intact (a same-volume move that
  /// kept the file name). The tags live on this row, so updating it in place is
  /// what preserves them — a rescan of the destination would otherwise find no
  /// row for the arriving file and reset its tags to empty.
  Future<void> relocateMedia({
    required String mediaId,
    required String newPath,
    required String newName,
    required String newDirectoryId,
    int? newSize,
    DateTime? newLastModified,
  }) async {
    await _executeSafely(() async {
      final existing = await _mediaStore.getByMediaId(mediaId);
      if (existing == null) {
        LoggingService.instance.warning(
          'Cannot relocate media $mediaId: no persisted record',
        );
        return;
      }

      await _warnIfPathTaken(newPath, byMediaId: mediaId);

      final directory = await _directoryStore.getByDirectoryId(newDirectoryId);
      await _mediaStore.writeTxn(() async {
        existing.path = newPath;
        existing.name = newName;
        existing.directoryId = newDirectoryId;
        existing.directory.value = directory;
        if (newSize != null) existing.size = newSize;
        if (newLastModified != null) existing.lastModified = newLastModified;
        await _mediaStore.put(existing);
      });
      _bumpGeneration();
    }, 'Failed to relocate media');
  }

  /// Re-keys the record for [oldMediaId] onto [newMedia].
  ///
  /// Used when a transfer changed the media id (a cross-volume move, or one
  /// renamed to avoid a collision — the file name is part of the id). The Isar
  /// primary key is derived from the media id, so this is a delete plus an
  /// insert rather than an update. The caller is responsible for carrying the
  /// tags over on [newMedia].
  Future<void> replaceMedia({
    required String oldMediaId,
    required MediaModel newMedia,
  }) async {
    await replaceMediaBatch([(oldMediaId: oldMediaId, newMedia: newMedia)]);
  }

  /// Batch form of [replaceMedia], for re-keying a moved directory's subtree.
  Future<void> replaceMediaBatch(
    List<({String oldMediaId, MediaModel newMedia})> entries,
  ) async {
    if (entries.isEmpty) {
      return;
    }

    await _executeSafely(() async {
      // Bulk inputs, operation-local caches: one media fetch for both the
      // old and new keys, one path-occupancy fetch for the collision
      // warnings, one tag-ownership union and one directory fetch per
      // distinct id — then a single delete plus a single putAll.
      final wantedIds = <String>{};
      for (final entry in entries) {
        wantedIds.add(entry.oldMediaId);
        wantedIds.add(entry.newMedia.id);
      }
      final rowsById = await _getRowsByMediaIds(wantedIds.toList());
      final persistedUnion = <String>{};
      for (final row in rowsById.values) {
        persistedUnion.addAll(row.tagIds);
      }
      final foreign = await _foreignTagIds(persistedUnion);
      final occupantByPath = await _occupantsByLowerPath(
        <String>[for (final entry in entries) entry.newMedia.path],
        rowsById,
      );
      final directories = await _getDirectoriesByIds(
        <String>{for (final entry in entries) entry.newMedia.directoryId},
      );

      final collections = <MediaCollection>[];
      final staleIds = <Id>[];
      for (final entry in entries) {
        final occupant = occupantByPath[entry.newMedia.path.toLowerCase()];
        if (occupant != null && occupant.mediaId != entry.newMedia.id) {
          LoggingService.instance.warning(
            'Writing media ${entry.newMedia.id} to ${entry.newMedia.path} '
            'will replace existing record ${occupant.mediaId} held at the '
            'same path',
          );
        }

        final collection = entry.newMedia.toCollection();
        final existing =
            rowsById[entry.oldMediaId] ?? rowsById[entry.newMedia.id];
        if (existing != null) {
          collection.tagIds = _mergeWithForeign(
            persisted: existing.tagIds,
            incoming: entry.newMedia.tagIds,
            foreign: foreign,
          );
        }
        collection.directory.value = directories[entry.newMedia.directoryId];
        collections.add(collection);

        // When the id survived the transfer the old and new rows are the same
        // record, so there is nothing to delete.
        if (entry.oldMediaId != entry.newMedia.id) {
          staleIds.add(mediaCollectionIdFromMediaId(entry.oldMediaId));
        }
      }

      await _mediaStore.writeTxn(() async {
        await _mediaStore.deleteByIds(staleIds);
        // Bounded writes inside the single delete+insert transaction: each
        // putAll carries at most [writeBatchSize] rows however large the
        // moved subtree is.
        for (
          var index = 0;
          index < collections.length;
          index += writeBatchSize
        ) {
          final end = (index + writeBatchSize).clamp(0, collections.length);
          final batch = collections.sublist(index, end);
          if (batch.isNotEmpty) {
            await _mediaStore.putAll(batch);
          }
        }
      });
      _bumpGeneration();
    }, 'Failed to replace media');
  }

  /// Loads every persisted record living under [directoryPath].
  ///
  /// Needed after a directory move: its descendants' paths and directory ids are
  /// all stale, and they are not reachable by directory id alone (an untracked
  /// subdirectory's children carry the *root's* directory id).
  Future<List<MediaModel>> getMediaUnderPath(String directoryPath) async {
    await _ensureReady();
    try {
      final all = await _mediaStore.getAll();
      return all
          .where(
            (collection) =>
                p.equals(directoryPath, collection.path) ||
                p.isWithin(directoryPath, collection.path),
          )
          .map((collection) => collection.toModel())
          .toList(growable: false);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PersistenceError('Failed to load media under path: $error'),
        stackTrace,
      );
    }
  }

  /// Streams physical subtree rows in bounded primary-key order for a move.
  ///
  /// Every profile's tags are preserved by [replaceMediaBatch]. New destination
  /// rows cannot enter later pages when their metadata identities change.
  Stream<List<MediaModel>> streamMediaUnderPath(String directoryPath) async* {
    await _ensureReady();
    final prefix = '${p.normalize(directoryPath)}${p.separator}';
    int? cursor;
    while (true) {
      final collection = _database.instance.collection<MediaCollection>();
      final rows = cursor == null
          ? await collection
                .where()
                .anyId()
                .filter()
                .pathStartsWith(prefix)
                .limit(256)
                .findAll()
          : await collection
                .where()
                .idGreaterThan(cursor)
                .filter()
                .pathStartsWith(prefix)
                .limit(256)
                .findAll();
      if (rows.isEmpty) {
        return;
      }
      cursor = rows.last.id;
      yield rows.map((row) => row.toModel()).toList(growable: false);
      if (rows.length < 256) {
        return;
      }
    }
  }

  /// Resolves directory identities for one moved page, never the whole library.
  Future<Map<String, String>> movedDirectoryIds(
    Iterable<String> directoryIds, {
    required String oldRoot,
    required String newRoot,
  }) async {
    await _ensureReady();
    final result = <String, String>{};
    final ids = directoryIds.toSet();
    if (ids.length > 256) {
      throw ArgumentError(
        'Directory identity resolution is bounded to 256 ids',
      );
    }
    for (final id in ids) {
      final record = await _directoryStore.getByDirectoryId(id);
      if (record != null &&
          (p.equals(record.path, oldRoot) ||
              p.isWithin(oldRoot, record.path))) {
        result[id] = generateDirectoryId(
          p.normalize(p.join(newRoot, p.relative(record.path, from: oldRoot))),
        );
      }
    }
    return result;
  }

  /// `path` is a unique index with `replace: true`, so writing a row whose path
  /// already belongs to a *different* record silently deletes that record. A
  /// miscomputed destination path would therefore destroy data instead of
  /// failing, which is worth a loud log.
  Future<void> _warnIfPathTaken(
    String path, {
    required String byMediaId,
  }) async {
    final occupant = await _mediaStore.getByPath(path);
    if (occupant != null && occupant.mediaId != byMediaId) {
      LoggingService.instance.warning(
        'Writing media $byMediaId to $path will replace existing record '
        '${occupant.mediaId} held at the same path',
      );
    }
  }

  /// Removes every persisted media entry.
  Future<void> clearMedia() async {
    await _executeSafely(
      () async => _mediaStore.clear(),
      'Failed to clear media cache',
    );
    _bumpGeneration();
  }

  /// Removes media whose [directoryId] values are positively orphaned,
  /// leaving entries (and their tag assignments) for known directories intact.
  ///
  /// Retention is real, not documentary: only rows whose directory id resolves
  /// to *no* directory record are deleted. Rows under a directory the store
  /// still knows — even one absent from the supplied list, which may simply be
  /// a partial list — are retained, because deleting them on the strength of
  /// a list that never claimed to be complete would destroy live tags.
  /// An empty [directoryIds] deletes nothing.
  Future<void> removeMediaNotInDirectories(List<String> directoryIds) async {
    if (directoryIds.isEmpty) {
      return;
    }

    var removedAny = false;
    await _executeSafely(() async {
      final allowedIds = directoryIds.toSet();
      final knownIds = <String>{...allowedIds};
      final directories = await _directoryStore.getAll();
      for (final directory in directories) {
        knownIds.add(directory.directoryId);
      }
      final allMedia = await _mediaStore.getAll();
      final orphanedIds = allMedia
          .where((media) => !knownIds.contains(media.directoryId))
          .map((media) => media.id)
          .toList(growable: false);

      if (orphanedIds.isNotEmpty) {
        await _mediaStore.writeTxn(() async {
          await _mediaStore.deleteByIds(orphanedIds);
        });
        removedAny = true;
      }
    }, 'Failed to prune orphaned media cache');
    if (removedAny) {
      _bumpGeneration();
    }
  }

  Future<void> _executeSafely(
    Future<void> Function() action,
    String errorMessage,
  ) async {
    try {
      await _ensureReady();
      await action();
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        PersistenceError('$errorMessage: $error'),
        stackTrace,
      );
    }
  }

  Future<void> _ensureReady() async {
    if (!_database.isOpen) {
      await _database.open();
    }
  }

  Future<List<MediaCollection>> _mapModels(List<MediaModel> media) async {
    if (media.isEmpty) {
      return const <MediaCollection>[];
    }

    // Bulk, operation-local caches: one media fetch for every incoming id,
    // one tag-ownership union for every persisted id, one directory fetch
    // per distinct id — then join everything in input order.
    final rowsById = await _getRowsByMediaIds(
      <String>[for (final model in media) model.id],
    );
    final persistedUnion = <String>{};
    for (final model in media) {
      final existing = rowsById[model.id];
      if (existing != null) {
        persistedUnion.addAll(existing.tagIds);
      }
    }
    final foreign = await _foreignTagIds(persistedUnion);
    final directories = await _getDirectoriesByIds(
      <String>{for (final model in media) model.directoryId},
    );

    final collections = <MediaCollection>[];
    for (final model in media) {
      final collection = model.toCollection();
      // The incoming model's tag ids are this profile's — they were read back
      // scoped. Persisting them as-is would drop the ids belonging to any other
      // profile that shares this media's directory, so merge against what is
      // already on the row.
      final existing = rowsById[model.id];
      if (existing != null) {
        collection.tagIds = _mergeWithForeign(
          persisted: existing.tagIds,
          incoming: model.tagIds,
          foreign: foreign,
        );
      }
      collection.directory.value = directories[model.directoryId];
      collections.add(collection);
    }
    return collections;
  }

  /// Bulk media fetch keyed by media id, preserving no order (callers join).
  ///
  /// Native stores read primary keys in bounded chunks through the bulk
  /// index path (signed-key safe: the chunk goes through the same primary
  /// key derivation as [MediaCollectionStore.getByMediaId]). Compatible
  /// stores mirror one full fetch and filter locally, so every caller still
  /// issues O(1) media reads instead of one per row.
  Future<Map<String, MediaCollection>> _getRowsByMediaIds(
    List<String> mediaIds,
  ) async {
    final unique = mediaIds.toSet().toList(growable: false);
    if (unique.isEmpty) {
      return <String, MediaCollection>{};
    }
    final store = _mediaStore;
    if (store is IsarMediaCollectionStore) {
      const int chunkSize = 100;
      final result = <String, MediaCollection>{};
      for (var index = 0; index < unique.length; index += chunkSize) {
        final end = (index + chunkSize).clamp(0, unique.length);
        final chunk = unique.sublist(index, end);
        final rows = await store.getByMediaIds(chunk);
        for (var i = 0; i < chunk.length; i++) {
          final row = rows[i];
          if (row != null) {
            result[chunk[i]] = row;
          }
        }
      }
      return result;
    }
    final wanted = unique.toSet();
    final all = await store.getAll();
    return <String, MediaCollection>{
      for (final row in all)
        if (wanted.contains(row.mediaId)) row.mediaId: row,
    };
  }

  /// One directory fetch per distinct id, shared by the whole operation.
  Future<Map<String, DirectoryCollection?>> _getDirectoriesByIds(
    Set<String> directoryIds,
  ) async {
    final result = <String, DirectoryCollection?>{};
    for (final directoryId in directoryIds) {
      result[directoryId] = await _directoryStore.getByDirectoryId(
        directoryId,
      );
    }
    return result;
  }

  /// Path-occupancy snapshot for the unique-path replacement warnings.
  ///
  /// Returns occupants keyed by lower-cased path. Native stores resolve the
  /// requested paths in chunked indexed unions (at most
  /// [tagResolveBatchSize] paths per union, merged like [_resolveTags]);
  /// compatible stores reuse the media rows already fetched for the
  /// operation, so no extra reads are needed.
  Future<Map<String, MediaCollection>> _occupantsByLowerPath(
    List<String> paths,
    Map<String, MediaCollection> prefetched,
  ) async {
    final unique = paths.toSet().toList(growable: false);
    if (unique.isEmpty) {
      return <String, MediaCollection>{};
    }
    final store = _mediaStore;
    if (store is IsarMediaCollectionStore) {
      final rows = await _getByPathsChunked(store, unique);
      final result = <String, MediaCollection>{};
      for (final row in rows) {
        result[row.path.toLowerCase()] = row;
      }
      // Index-normalization fallback for paths the bulk where missed: batched
      // case-insensitive filters (one per chunk) instead of one full-scan
      // filter probe per miss, so the normal case (unoccupied destinations)
      // costs a bounded query count however large the batch is.
      final missing = <String>[
        for (final path in unique)
          if (!result.containsKey(path.toLowerCase())) path,
      ];
      if (missing.isNotEmpty) {
        final wanted = <String>{for (final path in missing) path.toLowerCase()};
        final fallback = await _getByPathsFilterChunked(store, missing);
        for (final row in fallback) {
          final key = row.path.toLowerCase();
          if (wanted.contains(key)) {
            result.putIfAbsent(key, () => row);
          }
        }
      }
      return result;
    }
    final wanted = <String>{for (final path in unique) path.toLowerCase()};
    final result = <String, MediaCollection>{};
    // Prefer the already-fetched rows; fall back to one mirrored scan only
    // when a requested path is not among them.
    for (final row in prefetched.values) {
      final key = row.path.toLowerCase();
      if (wanted.contains(key)) {
        result[key] = row;
      }
    }
    if (result.length < wanted.length) {
      final all = await store.getAll();
      for (final row in all) {
        final key = row.path.toLowerCase();
        if (wanted.contains(key) && !result.containsKey(key)) {
          result[key] = row;
        }
      }
    }
    return result;
  }

  /// Pure join of [_mergeTagIds]: [foreign] is the pre-resolved union of
  /// foreign-owned ids, so per-row merges need no further I/O.
  List<String> _mergeWithForeign({
    required List<String> persisted,
    required List<String> incoming,
    required Set<String> foreign,
  }) {
    if (persisted.isEmpty) {
      return List<String>.from(incoming);
    }
    return <String>[
      ...persisted.where(foreign.contains),
      ...incoming.where((tagId) => !foreign.contains(tagId)),
    ];
  }

  /// Rewrites [persisted] so this profile's tag ids become [incoming], leaving
  /// every other profile's ids on the row untouched.
  ///
  /// Tag ids that resolve to no tag are dropped: they are assignments to tags
  /// that have since been deleted, and nothing can render them.
  Future<List<String>> _mergeTagIds({
    required List<String> persisted,
    required List<String> incoming,
  }) async {
    if (persisted.isEmpty) {
      return List<String>.from(incoming);
    }

    final foreign = await _foreignTagIds(persisted);
    return <String>[
      ...persisted.where(foreign.contains),
      ...incoming.where((tagId) => !foreign.contains(tagId)),
    ];
  }

  /// The subset of [tagIds] owned by a profile other than this one.
  Future<Set<String>> _foreignTagIds(Iterable<String> tagIds) async {
    final rows = await _resolveTags(tagIds);
    return <String>{
      for (final row in rows)
        if (row.profileId != profileId) row.tagId,
    };
  }

  /// The subset of [tagIds] owned by this profile.
  Future<Set<String>> _profileTagIds(Iterable<String> tagIds) async {
    final rows = await _resolveTags(tagIds);
    return <String>{
      for (final row in rows)
        if (row.profileId == profileId) row.tagId,
    };
  }

  Future<List<TagCollection>> _resolveTags(Iterable<String> tagIds) async {
    final unique = tagIds.toSet().toList(growable: false);
    if (unique.isEmpty) {
      return const <TagCollection>[];
    }
    if (unique.length <= tagResolveBatchSize) {
      return _tagStore.getByTagIds(unique);
    }
    final resolved = <TagCollection>[];
    for (var index = 0; index < unique.length; index += tagResolveBatchSize) {
      final end = (index + tagResolveBatchSize).clamp(0, unique.length);
      resolved.addAll(await _tagStore.getByTagIds(unique.sublist(index, end)));
    }
    return resolved;
  }

  /// Chunked path union mirroring [_resolveTags]: at most
  /// [tagResolveBatchSize] paths per store call, merged back into one list.
  Future<List<MediaCollection>> _getByPathsChunked(
    IsarMediaCollectionStore store,
    List<String> paths,
  ) async {
    if (paths.length <= tagResolveBatchSize) {
      return store.getByPaths(paths);
    }
    final merged = <MediaCollection>[];
    for (var index = 0; index < paths.length; index += tagResolveBatchSize) {
      final end = (index + tagResolveBatchSize).clamp(0, paths.length);
      merged.addAll(await store.getByPaths(paths.sublist(index, end)));
    }
    return merged;
  }

  /// Chunked path-filter union mirroring [_resolveTags] and
  /// [_getByPathsChunked].
  Future<List<MediaCollection>> _getByPathsFilterChunked(
    IsarMediaCollectionStore store,
    List<String> paths,
  ) async {
    if (paths.length <= tagResolveBatchSize) {
      return store.getByPathsFilter(paths);
    }
    final merged = <MediaCollection>[];
    for (var index = 0; index < paths.length; index += tagResolveBatchSize) {
      final end = (index + tagResolveBatchSize).clamp(0, paths.length);
      merged.addAll(await store.getByPathsFilter(paths.sublist(index, end)));
    }
    return merged;
  }

  /// Maps [collections] to models with other profiles' tag ids hidden.
  ///
  /// Only ids that resolve to a tag owned by *another* profile are removed. An id
  /// that resolves to nothing — an assignment to a tag that has since been
  /// deleted — is left alone: those were already tolerated before profiles
  /// existed, `TagLookup` drops them when it renders, and treating them as
  /// foreign here would mean a missing tag row could silently unassign tags.
  Future<List<MediaModel>> _toScopedModels(
    List<MediaCollection> collections,
  ) async {
    if (collections.isEmpty) {
      return const <MediaModel>[];
    }

    final foreign = await _foreignTagIds(
      collections.expand((collection) => collection.tagIds),
    );
    if (foreign.isEmpty) {
      return collections
          .map((collection) => collection.toModel())
          .toList(growable: false);
    }

    return collections
        .map(
          (collection) => collection.toModel().copyWith(
            tagIds: collection.tagIds
                .where((tagId) => !foreign.contains(tagId))
                .toList(growable: false),
          ),
        )
        .toList(growable: false);
  }

  static DirectoryCollectionStore _defaultDirectoryStoreBuilder(
    IsarDatabase database,
  ) {
    return IsarDirectoryCollectionStore(database);
  }

  static TagCollectionStore _defaultTagStoreBuilder(IsarDatabase database) {
    return IsarTagCollectionStore(database);
  }

  static MediaCollectionStore _defaultMediaStoreBuilder(IsarDatabase database) {
    return IsarMediaCollectionStore(database);
  }
}

/// Abstraction for interacting with persisted [MediaCollection] objects.
abstract interface class MediaCollectionStore {
  Future<List<MediaCollection>> getAll();

  Future<void> putAll(List<MediaCollection> media);

  Future<void> put(MediaCollection media);

  Future<void> clear();

  Future<MediaCollection?> getById(Id id);

  Future<MediaCollection?> getByMediaId(String mediaId);

  /// Looks up the record currently occupying [path]. Case-insensitive, matching
  /// the unique index on `MediaCollection.path`.
  Future<MediaCollection?> getByPath(String path);

  Future<List<MediaCollection>> getByDirectoryId(String directoryId);

  Future<void> deleteByIds(List<Id> ids);

  Future<T> writeTxn<T>(Future<T> Function() action);
}

class IsarMediaCollectionStore implements MediaCollectionStore {
  IsarMediaCollectionStore(this._database);

  final IsarDatabase _database;

  Isar get _isar => _database.instance;

  IsarCollection<MediaCollection> get _collection =>
      _isar.collection<MediaCollection>();

  @override
  Future<List<MediaCollection>> getAll() {
    return _collection.where().findAll();
  }

  @override
  Future<void> putAll(List<MediaCollection> media) async {
    await _collection.putAll(media);
  }

  @override
  Future<void> put(MediaCollection media) {
    return _collection.put(media);
  }

  @override
  Future<void> clear() async {
    await _isar.writeTxn(() async => _collection.clear());
  }

  @override
  Future<MediaCollection?> getById(Id id) {
    return _collection.get(id);
  }

  @override
  Future<MediaCollection?> getByMediaId(String mediaId) {
    return _collection.get(mediaCollectionIdFromMediaId(mediaId));
  }

  @override
  Future<MediaCollection?> getByPath(String path) {
    // Indexed lookup first: `path` is a unique `caseSensitive: false` index,
    // so the where clause resolves without scanning. A case-insensitive
    // filter remains as a fallback for values the index normalizes
    // differently, at single-row cost.
    return _collection.where().pathEqualTo(path).findFirst().then((
      found,
    ) async {
      if (found != null) {
        return found;
      }
      return _collection
          .filter()
          .pathEqualTo(path, caseSensitive: false)
          .findFirst();
    });
  }

  @override
  Future<List<MediaCollection>> getByDirectoryId(String directoryId) {
    // Indexed equality on `directoryId` instead of a full-collection filter
    // scan. Retains the same result contract for existing callers.
    return _collection.where().directoryIdEqualTo(directoryId).findAll();
  }

  /// Fetches one bounded page of a directory's rows in index order.
  ///
  /// Lets multi-directory and filtered queries stream a large directory in
  /// chunks instead of materializing it; callers sort with the shared
  /// canonical comparator before slicing user-visible pages.
  Future<List<MediaCollection>> fetchByDirectoryId(
    String directoryId, {
    required int offset,
    required int limit,
  }) {
    return _collection
        .where()
        .directoryIdEqualTo(directoryId)
        .offset(offset)
        .limit(limit)
        .findAll();
  }

  /// Counts the rows carrying [directoryId] through the same index.
  Future<int> countByDirectoryId(String directoryId) {
    return _collection.where().directoryIdEqualTo(directoryId).count();
  }

  /// Selects one page of a single directory through an indexed fetch plus
  /// the shared canonical in-memory ordering.
  ///
  /// Database `sortBy` order is binary code-unit order and must never decide
  /// user-visible pages: it ranks `Zebra.jpg` before `apple.jpg` while the
  /// in-memory path does the opposite. So this fetches the directory's rows
  /// through the `directoryId` index (bounded by
  /// [PagedMediaRepository.maxGeneralCandidates] as defense-in-depth;
  /// callers pre-check the exact count) and sorts them with
  /// [IsarMediaQuery.sortOrdered] — literally the same comparator the
  /// general path uses — before slicing.
  Future<List<MediaCollection>> whereDirectoryPage(
    String directoryId, {
    required int offset,
    required int limit,
    required MediaSortField sortField,
    required bool ascending,
  }) async {
    final rows = await _collection
        .where()
        .directoryIdEqualTo(directoryId)
        .limit(PagedMediaRepository.maxGeneralCandidates)
        .findAll();
    if (rows.isEmpty) {
      return const <MediaCollection>[];
    }
    final byMediaId = <String, MediaCollection>{
      for (final row in rows) row.mediaId: row,
    };
    final models = rows.map((row) => row.toModel()).toList(growable: false);
    const IsarMediaQuery().sortOrdered(
      models,
      MediaQuery(sortField: sortField, ascending: ascending),
    );
    if (offset >= models.length) {
      return const <MediaCollection>[];
    }
    final end = (offset + limit).clamp(0, models.length);
    return <MediaCollection>[
      for (final model in models.sublist(offset, end)) byMediaId[model.id]!,
    ];
  }

  /// Fetches up to [limit] rows ordered by primary key after [afterId].
  ///
  /// Works for negative ids too: the cursor is a plain lower bound, and
  /// [MediaCollection] ids are signed hashes. Null [afterId] starts from
  /// the smallest key.
  Future<List<MediaCollection>> fetchIdOrdered({
    required Id? afterId,
    required int limit,
  }) {
    final base = afterId == null
        ? _collection.where().anyId()
        : _collection.where().idGreaterThan(afterId);
    return base.limit(limit).findAll();
  }

  /// Bulk primary-key read aligned with the input media ids.
  ///
  /// Optional native capability (not on [MediaCollectionStore] so compatible
  /// fakes keep working): one `getAll` per chunk instead of one `get` per
  /// row. Signed-key safe — the chunk goes through the same
  /// [mediaCollectionIdFromMediaId] derivation as [getByMediaId]. The
  /// returned list aligns with [mediaIds] with nulls for missing rows.
  /// Implemented through [getByIds] so the delete/probe bulk path shares
  /// the one aligned primitive.
  Future<List<MediaCollection?>> getByMediaIds(List<String> mediaIds) {
    if (mediaIds.isEmpty) {
      return Future.value(const <MediaCollection?>[]);
    }
    final ids = <Id>[
      for (final mediaId in mediaIds) mediaCollectionIdFromMediaId(mediaId),
    ];
    return getByIds(ids);
  }

  /// Bulk primary-key read aligned with [ids], with nulls for missing rows.
  Future<List<MediaCollection?>> getByIds(List<Id> ids) {
    if (ids.isEmpty) {
      return Future.value(const <MediaCollection?>[]);
    }
    return _collection.getAll(ids);
  }

  /// Bulk path-occupancy read for the unique-path replacement warnings.
  ///
  /// One indexed union instead of one lookup per path. Case-insensitive
  /// through the `path` index, matching [getByPath]; callers apply the
  /// batched [getByPathsFilter] fallback for values the index normalizes
  /// differently. Chunked at [IsarMediaDataSource.tagResolveBatchSize] like
  /// [_resolveTags] so thousands of moved paths never build one giant
  /// anyOf; chunks are merged back into one result.
  Future<List<MediaCollection>> getByPaths(List<String> paths) async {
    if (paths.isEmpty) {
      return const <MediaCollection>[];
    }
    if (paths.length <= IsarMediaDataSource.tagResolveBatchSize) {
      return _collection
          .where()
          .anyOf(paths, (query, path) => query.pathEqualTo(path))
          .findAll();
    }
    final merged = <MediaCollection>[];
    for (
      var index = 0;
      index < paths.length;
      index += IsarMediaDataSource.tagResolveBatchSize
    ) {
      final end = (index + IsarMediaDataSource.tagResolveBatchSize).clamp(
        0,
        paths.length,
      );
      merged.addAll(
        await _collection
            .where()
            .anyOf(
              paths.sublist(index, end),
              (query, path) => query.pathEqualTo(path),
            )
            .findAll(),
      );
    }
    return merged;
  }

  /// Bulk case-insensitive path-occupancy read for the replacement warnings.
  ///
  /// One filter union instead of one full-scan filter probe per miss: union
  /// of the per-path [getByPath] filter fallbacks (same case-insensitive
  /// predicate) with a bounded query count. Chunked at
  /// [IsarMediaDataSource.tagResolveBatchSize] like [_resolveTags] and
  /// [getByPaths]; chunks are merged back into one result.
  Future<List<MediaCollection>> getByPathsFilter(List<String> paths) async {
    if (paths.isEmpty) {
      return const <MediaCollection>[];
    }
    if (paths.length <= IsarMediaDataSource.tagResolveBatchSize) {
      return _collection
          .filter()
          .anyOf(
            paths,
            (query, path) => query.pathEqualTo(path, caseSensitive: false),
          )
          .findAll();
    }
    final merged = <MediaCollection>[];
    for (
      var index = 0;
      index < paths.length;
      index += IsarMediaDataSource.tagResolveBatchSize
    ) {
      final end = (index + IsarMediaDataSource.tagResolveBatchSize).clamp(
        0,
        paths.length,
      );
      merged.addAll(
        await _collection
            .filter()
            .anyOf(
              paths.sublist(index, end),
              (query, path) => query.pathEqualTo(path, caseSensitive: false),
            )
            .findAll(),
      );
    }
    return merged;
  }

  /// First [limit] rows carrying [directoryId] in index order.
  ///
  /// Rewriting each returned batch drains the bucket, so repeated calls make
  /// progress with no offset and no skipped rows even as rows leave the
  /// bucket mid-migration.
  Future<List<MediaCollection>> fetchFirstByDirectoryId(
    String directoryId, {
    required int limit,
  }) {
    return _collection
        .where()
        .directoryIdEqualTo(directoryId)
        .limit(limit)
        .findAll();
  }

  /// Deletes [ids] returning how many rows vanished.
  ///
  /// Lets callers skip existence probes: a zero count keeps the operation
  /// generation-neutral without a separate read.
  Future<int> deleteByIdsReturningCount(List<Id> ids) {
    if (ids.isEmpty) {
      return Future.value(0);
    }
    return _collection.deleteAll(ids);
  }

  @override
  Future<void> deleteByIds(List<Id> ids) async {
    if (ids.isEmpty) {
      return;
    }
    await _collection.deleteAll(ids);
  }

  @override
  Future<T> writeTxn<T>(Future<T> Function() action) {
    return _isar.writeTxn(action);
  }
}
