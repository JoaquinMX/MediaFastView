import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../../core/services/bookmark_service.dart';
import '../../../../core/services/file_transfer_result.dart';
import '../../../../core/services/logging_service.dart';
import '../../../../shared/utils/directory_id_utils.dart';
import '../../../../shared/utils/media_id_utils.dart';
import '../../../favorites/domain/entities/favorite_entity.dart';
import '../../../favorites/domain/entities/favorite_item_type.dart';
import '../../../favorites/domain/repositories/favorites_repository.dart';
import '../../data/isar/isar_media_data_source.dart';
import '../../data/models/media_model.dart';
import '../entities/media_entity.dart';
import '../repositories/directory_repository.dart';
import '../repositories/directory_cover_repository.dart';

/// What the reconciler did, from the caller's point of view.
class ReconciledTransfer {
  const ReconciledTransfer({
    required this.media,
    required this.identityChanged,
  });

  /// The item as it now exists at the destination.
  final MediaEntity media;

  /// Whether the media id changed. When it did, anything keyed by the old id
  /// (favorites, the favorites view models) has been re-keyed and needs a
  /// refresh.
  final bool identityChanged;
}

/// Brings the cache back in line with the filesystem after a move or copy.
///
/// This exists because the cache would otherwise silently lose data. A rescan of
/// the destination merges tags by media id from *that directory's* rows only, so
/// a file arriving from elsewhere would be found with no matching row and have
/// its tags reset to empty; a rescan of the source would delete its row
/// outright. Reconciling the row first — id, path, directory, tags and favorite
/// — makes every later rescan a no-op that preserves everything.
///
/// Callers must therefore run this **before** invalidating any provider.
class ReconcileTransferredMediaUseCase {
  const ReconcileTransferredMediaUseCase(
    this._mediaDataSource,
    this._favoritesRepository,
    this._directoryRepository,
    this._bookmarkService, {
    DirectoryCoverRepository? directoryCoverRepository,
    Stream<List<MediaModel>> Function(String path)? subtreePages,
    Future<void> Function(String oldPath, String newPath)?
    directoryTreeReconciler,
    Future<String?> Function(String path, String? bookmarkData)?
    resolveDestinationDirectory,
    Future<FileStat?> Function(String path)? statFile,
  }) : _directoryCoverRepository = directoryCoverRepository,
       _subtreePages = subtreePages,
       _directoryTreeReconciler = directoryTreeReconciler,
       _resolveDestinationDirectory = resolveDestinationDirectory,
       _statFile = statFile;

  final IsarMediaDataSource _mediaDataSource;
  final FavoritesRepository _favoritesRepository;
  final DirectoryRepository _directoryRepository;
  final BookmarkService _bookmarkService;
  final DirectoryCoverRepository? _directoryCoverRepository;
  final Stream<List<MediaModel>> Function(String path)? _subtreePages;
  final Future<void> Function(String oldPath, String newPath)?
  _directoryTreeReconciler;
  final Future<String?> Function(String path, String? bookmarkData)?
  _resolveDestinationDirectory;
  final Future<FileStat?> Function(String path)? _statFile;

  /// Small fixed parallelism for preparing per-page stats.
  ///
  /// Keeps one page's filesystem probes bounded while still overlapping the
  /// latency of cold stats. Replacements stay deterministic: results are
  /// re-associated by index and a single [IsarMediaDataSource.replaceMediaBatch]
  /// is issued per page in input order.
  static const int statConcurrency = 8;

  /// Bounds one descendant page when the injected pager is absent and the
  /// store falls back to a chunked in-memory read.
  static const int descendantPageSize = 256;

  Future<ReconciledTransfer> call({
    required MediaEntity source,
    required FileTransferResult transfer,
    required String destinationDirectoryPath,
    required TransferMode mode,
    String? destinationBookmarkData,
    bool copyInheritsTags = true,
  }) async {
    // Statting the destination needs sandboxed read access, and so does the
    // subtree pass below.
    final scopedPath = await _beginAccess(destinationBookmarkData);
    try {
      final resolveDirectory = _resolveDestinationDirectory;
      final resolvedDirectoryPath = await resolveDirectory?.call(
        destinationDirectoryPath,
        destinationBookmarkData,
      );
      final resolvedReceiptParent = await resolveDirectory?.call(
        p.dirname(transfer.destinationPath),
        destinationBookmarkData,
      );
      final effectiveDirectoryPath = resolvedDirectoryPath == null
          ? destinationDirectoryPath
          : p.normalize(resolvedDirectoryPath);
      final effectiveTransfer =
          resolvedDirectoryPath != null &&
              resolvedReceiptParent != null &&
              p.normalize(resolvedReceiptParent) == effectiveDirectoryPath
          ? FileTransferResult(
              sourcePath: transfer.sourcePath,
              destinationPath: p.normalize(
                p.join(
                  resolvedReceiptParent,
                  p.basename(transfer.destinationPath),
                ),
              ),
              renamed: transfer.renamed,
              sameVolume: transfer.sameVolume,
              size: transfer.size,
              lastModified: transfer.lastModified,
              isDirectory: transfer.isDirectory,
            )
          : transfer;
      if (source.type == MediaType.directory) {
        if (mode == TransferMode.copy) {
          final copied = MediaModel(
            id: generateMediaIdFromPath(effectiveTransfer.destinationPath),
            path: effectiveTransfer.destinationPath,
            name: p.basename(effectiveTransfer.destinationPath),
            type: MediaType.directory,
            size: 0,
            lastModified: effectiveTransfer.lastModified,
            tagIds: copyInheritsTags
                ? List<String>.from(source.tagIds)
                : const <String>[],
            directoryId: generateDirectoryId(effectiveDirectoryPath),
          );
          // Copies are distinct files. Never rebase originals, their shared
          // roots, favorites, covers, or collection organization onto a copy.
          await _mediaDataSource.upsertMedia(<MediaModel>[copied]);
          return ReconciledTransfer(
            media: _toEntity(copied),
            identityChanged: false,
          );
        }
        final reconciled = await _reconcileDirectory(
          source: source,
          transfer: effectiveTransfer,
          destinationDirectoryPath: effectiveDirectoryPath,
        );
        await _directoryCoverRepository?.rebaseDirectoryTree(
          oldRootPath: source.path,
          newRootPath: effectiveTransfer.destinationPath,
        );
        return reconciled;
      }
      final reconciled = await _reconcileFile(
        source: source,
        transfer: effectiveTransfer,
        destinationDirectoryPath: effectiveDirectoryPath,
        mode: mode,
        copyInheritsTags: copyInheritsTags,
      );
      if (mode == TransferMode.move) {
        await _directoryCoverRepository?.reconcileMediaMove(
          oldPath: source.path,
          newPath: effectiveTransfer.destinationPath,
        );
      }
      return reconciled;
    } finally {
      await _endAccess(scopedPath);
    }
  }

  // MARK: files

  Future<ReconciledTransfer> _reconcileFile({
    required MediaEntity source,
    required FileTransferResult transfer,
    required String destinationDirectoryPath,
    required TransferMode mode,
    required bool copyInheritsTags,
  }) async {
    final newPath = transfer.destinationPath;
    final newName = p.basename(newPath);
    final newDirectoryId = generateDirectoryId(destinationDirectoryPath);
    // A failed stat must stay LOUD: an id derived from stale fallback metadata
    // mis-keys the row, and a later scan re-adds the file untagged while the
    // stale row is deleted (tag/favorite loss).
    final destStat = await _statOrNull(newPath);
    if (destStat == null) {
      LoggingService.instance.warning(
        'Could not stat $newPath after the transfer; falling back to the '
        'values reported by the native call',
      );
      if (mode == TransferMode.move && !transfer.sameVolume) {
        // Cross-volume moves change size/modification time, so the fallback
        // metadata cannot produce the id a scan will compute. Keep the old
        // identity on the rebased path (tags and favorite survive untouched)
        // and mark the row for re-reconcile instead of committing a mis-keyed
        // id.
        LoggingService.instance.warning(
          'Cross-volume move of ${source.path} without a destination stat: '
          'keeping id ${source.id} at $newPath; re-run the reconcile once '
          'the destination is stat-able',
        );
        await _mediaDataSource.relocateMedia(
          mediaId: source.id,
          newPath: newPath,
          newName: newName,
          newDirectoryId: newDirectoryId,
          newSize: transfer.size,
          newLastModified: transfer.lastModified,
        );
        return ReconciledTransfer(
          media: source.copyWith(
            path: newPath,
            name: newName,
            directoryId: newDirectoryId,
            size: transfer.size,
            lastModified: transfer.lastModified,
          ),
          identityChanged: false,
        );
      }
    }
    final stat = destStat ?? _SyntheticStat(transfer.size, transfer.lastModified);

    final newId = generateMediaIdFromMetadata(
      size: stat.size,
      lastModified: stat.modified,
      fileName: newName,
    );

    if (mode == TransferMode.copy) {
      // A copy must never reuse its source's id: the cache is keyed by it, so
      // persisting a colliding row would overwrite the source's own record. The
      // native copy stamps a fresh modification time to prevent exactly this, so
      // reaching here means that stamp failed — leave the cache alone and let
      // the destination's next scan index the copy from scratch.
      if (newId == source.id) {
        LoggingService.instance.error(
          'Copy of ${source.path} kept its source id; skipping cache write to '
          'avoid overwriting the original record',
        );
        return ReconciledTransfer(
          media: source.copyWith(path: newPath, name: newName),
          identityChanged: false,
        );
      }

      final copy = MediaModel(
        id: newId,
        path: newPath,
        name: newName,
        type: source.type,
        size: stat.size,
        lastModified: stat.modified,
        tagIds: copyInheritsTags ? List<String>.from(source.tagIds) : const [],
        directoryId: newDirectoryId,
      );
      // Upsert, not replace: the source's row has to survive.
      await _mediaDataSource.upsertMedia([copy]);

      // The copy deliberately does not inherit the favorite: a favorite is a
      // curated pointer to an item, and duplicating the item shouldn't duplicate
      // the entry in the favorites grid.
      return ReconciledTransfer(media: _toEntity(copy), identityChanged: false);
    }

    // A move keeps the id only when the size, modification time and name all
    // survive — so a cross-volume move changes it, and so does a move that was
    // renamed to dodge a collision, even on the same volume. Compare the ids
    // rather than trusting `sameVolume`.
    if (newId == source.id) {
      await _mediaDataSource.relocateMedia(
        mediaId: source.id,
        newPath: newPath,
        newName: newName,
        newDirectoryId: newDirectoryId,
        newSize: stat.size,
        newLastModified: stat.modified,
      );
      // The tags live on the row we just updated and the favorite is keyed by an
      // id that did not change, so both carry over untouched.
      return ReconciledTransfer(
        media: source.copyWith(
          path: newPath,
          name: newName,
          directoryId: newDirectoryId,
          size: stat.size,
          lastModified: stat.modified,
        ),
        identityChanged: false,
      );
    }

    final moved = MediaModel(
      id: newId,
      path: newPath,
      name: newName,
      type: source.type,
      size: stat.size,
      lastModified: stat.modified,
      tagIds: List<String>.from(source.tagIds),
      directoryId: newDirectoryId,
    );
    await _mediaDataSource.replaceMedia(oldMediaId: source.id, newMedia: moved);
    final favorites = await _loadFavoriteSnapshot();
    await _remapFavoriteWithSnapshot(
      favorites,
      oldId: source.id,
      newId: newId,
      type: FavoriteItemType.media,
    );

    return ReconciledTransfer(media: _toEntity(moved), identityChanged: true);
  }

  // MARK: directories

  Future<ReconciledTransfer> _reconcileDirectory({
    required MediaEntity source,
    required FileTransferResult transfer,
    required String destinationDirectoryPath,
  }) async {
    final oldPath = source.path;
    final newPath = transfer.destinationPath;
    final newName = p.basename(newPath);
    // A directory's id is its path, so a move always changes it.
    final newId = generateMediaIdFromPath(newPath);

    // One typed snapshot for the whole move: every favorite remap below
    // reuses it instead of re-reading the full list per row. The map is
    // updated in place as remaps land so later pages observe earlier ones.
    final favoriteSnapshot = await _loadFavoriteSnapshot();

    final trackedRoot = await _directoryRepository.getDirectoryById(source.id);
    if (_directoryTreeReconciler case final reconcileTree?) {
      await reconcileTree(oldPath, newPath);
    }
    if (trackedRoot != null) {
      // Re-keys the directory record onto its new path and migrates the media
      // rows that referenced the old directory id, preserving the tags,
      // bookmark and scan fingerprints on the record.
      if (_directoryTreeReconciler == null) {
        await _directoryRepository.updateDirectoryMetadata(
          source.id,
          path: newPath,
          name: newName,
        );
      }
      await _remapFavoriteWithSnapshot(
        favoriteSnapshot,
        oldId: source.id,
        newId: generateDirectoryId(newPath),
        type: FavoriteItemType.directory,
      );
    }

    // The directory's own row in its parent's grid, if the parent was scanned.
    final movedRow = MediaModel(
      id: newId,
      path: newPath,
      name: newName,
      type: MediaType.directory,
      size: 0,
      lastModified: transfer.lastModified,
      tagIds: List<String>.from(source.tagIds),
      directoryId: generateDirectoryId(destinationDirectoryPath),
    );
    await _mediaDataSource.replaceMedia(
      oldMediaId: source.id,
      newMedia: movedRow,
    );
    await _remapFavoriteWithSnapshot(
      favoriteSnapshot,
      oldId: source.id,
      newId: newId,
      type: FavoriteItemType.media,
    );

    // Bounded descendant reads: the injected pager when tests supply one,
    // otherwise the production primary-key-ordered subtree stream (with a
    // chunked in-memory fallback for stores without native Isar). One
    // replaceMediaBatch per page keeps writes bounded; the security scope
    // opened in [call] is held until this loop completes.
    //
    // Every page is processed in chunks of at most [descendantPageSize] rows
    // regardless of the pager page size: [IsarMediaDataSource.movedDirectoryIds]
    // rejects more than 256 ids per call, so an oversized injected page must
    // never reach it whole.
    var completedPages = 0;
    try {
      await for (final page in _descendantPages(oldPath)) {
        for (
          var start = 0;
          start < page.length;
          start += descendantPageSize
        ) {
          final end = (start + descendantPageSize).clamp(0, page.length);
          final chunk = page.sublist(start, end);
          final directoryIds = await _mediaDataSource.movedDirectoryIds(
            chunk.map((row) => row.directoryId),
            oldRoot: oldPath,
            newRoot: newPath,
          );
          await _reconcileSubtree(
            descendants: chunk,
            oldPath: oldPath,
            newPath: newPath,
            directoryIds: directoryIds,
            favoriteSnapshot: favoriteSnapshot,
          );
        }
        completedPages++;
      }
    } catch (e) {
      // Multi-page reconcile commits one batch per page, so a mid-loop
      // failure leaves a PARTIAL move: earlier pages are rebased (with tags
      // and favorites carried over) while later pages still point at the old
      // subtree. That state is resumable — re-running this reconcile picks up
      // exactly the rows still under [oldPath] — but it must complete before
      // any pruneMissingMedia pass, which would otherwise delete the
      // not-yet-reconciled rows (and their tags/favorites) as missing.
      LoggingService.instance.error(
        'PARTIAL directory move of $oldPath to $newPath: failed after '
        '$completedPages page(s); ${e.toString()}. Re-run the reconcile to '
        'completion before pruneMissingMedia or the un-reconciled rows may '
        'be pruned (tag/favorite loss).',
      );
      rethrow;
    }

    return ReconciledTransfer(
      media: _toEntity(movedRow),
      identityChanged: true,
    );
  }

  /// Rewrites every cached row that lived under the moved directory.
  ///
  /// Their paths are all stale, and on a cross-volume move so are their ids
  /// (every file's modification time changed). Each row is re-stat'ed rather
  /// than branching on `sameVolume`, which collapses to a harmless in-place
  /// update when the ids turn out unchanged.
  ///
  /// Stats for one page are prepared with small fixed concurrency and then
  /// re-associated by index, so replacements are deterministic and a single
  /// [IsarMediaDataSource.replaceMediaBatch] covers the page.
  Future<void> _reconcileSubtree({
    required List<MediaModel> descendants,
    required String oldPath,
    required String newPath,
    Map<String, String> directoryIds = const <String, String>{},
    required Map<String, FavoriteEntity> favoriteSnapshot,
  }) async {
    if (descendants.isEmpty) {
      return;
    }

    // A row's directoryId is the directory whose grid last scanned it. Those
    // that sit inside the moved subtree have moved too, so their ids are
    // remapped; a row scanned by a directory outside the subtree has lost that
    // association entirely and is re-attributed to the moved directory, which is
    // the nearest scanned ancestor that travelled with it.
    final directoryIdRemap = <String, String>{
      ...directoryIds,
      generateDirectoryId(oldPath): generateDirectoryId(newPath),
    };
    for (final row in descendants) {
      if (row.type != MediaType.directory) continue;
      directoryIdRemap[generateDirectoryId(row.path)] = generateDirectoryId(
        _rebase(row.path, oldPath, newPath),
      );
    }

    // Rebase every path first: stats run against the destination locations.
    final rebasedPaths = <String>[
      for (final row in descendants) _rebase(row.path, oldPath, newPath),
    ];
    final stats = await _statMany(rebasedPaths, descendants);

    final entries = <({String oldMediaId, MediaModel newMedia})>[];
    final favoriteRemaps = <({String oldId, String newId})>[];

    for (var index = 0; index < descendants.length; index++) {
      final row = descendants[index];
      final rebased = rebasedPaths[index];
      final name = p.basename(rebased);
      final directoryId =
          directoryIdRemap[row.directoryId] ?? generateDirectoryId(newPath);

      final String newId;
      int size = row.size;
      DateTime lastModified = row.lastModified;

      if (row.type == MediaType.directory) {
        newId = generateMediaIdFromPath(rebased);
      } else {
        final stat = stats[index];
        if (stat != null) {
          size = stat.size;
          lastModified = stat.modified;
          newId = generateMediaIdFromMetadata(
            size: size,
            lastModified: lastModified,
            fileName: name,
          );
        } else {
          // A failed stat must stay LOUD and must never mint an id from stale
          // row metadata: on a changed-volume move that id mis-keys the row,
          // and a later scan deletes the tagged row and re-adds it untagged.
          // Keep the old identity on the rebased path (tags and favorites
          // survive) and mark the row for re-reconcile.
          LoggingService.instance.warning(
            'Could not stat $rebased during the move of $oldPath; keeping '
            'cached id ${row.id} and marking it for re-reconcile',
          );
          newId = row.id;
        }
      }

      entries.add((
        oldMediaId: row.id,
        newMedia: row.copyWith(
          id: newId,
          path: rebased,
          name: name,
          size: size,
          lastModified: lastModified,
          directoryId: directoryId,
        ),
      ));

      if (newId != row.id) {
        favoriteRemaps.add((oldId: row.id, newId: newId));
      }
    }

    await _mediaDataSource.replaceMediaBatch(entries);

    for (final remap in favoriteRemaps) {
      await _remapFavoriteWithSnapshot(
        favoriteSnapshot,
        oldId: remap.oldId,
        newId: remap.newId,
        type: FavoriteItemType.media,
      );
    }
  }

  /// Stats every non-directory destination path with small fixed concurrency.
  ///
  /// Returns one slot per input row: the stat for files, null for directories
  /// and for files that could not be stat'ed (the caller falls back to the
  /// row's own size/modified). Order matches the input so replacements stay
  /// deterministic.
  Future<List<FileStat?>> _statMany(
    List<String> rebasedPaths,
    List<MediaModel> rows,
  ) async {
    final stats = List<FileStat?>.filled(rebasedPaths.length, null);
    for (var start = 0; start < rebasedPaths.length; start += statConcurrency) {
      final end = (start + statConcurrency).clamp(0, rebasedPaths.length);
      await Future.wait(<Future<void>>[
        for (var i = start; i < end; i++)
          if (rows[i].type != MediaType.directory)
            _statOrNull(rebasedPaths[i]).then((stat) => stats[i] = stat),
      ]);
    }
    return stats;
  }

  /// Bounded descendant pages for a directory move.
  ///
  /// Prefers the injected pager (tests and the injected-store path), then the
  /// production primary-key-ordered subtree stream. Stores without native Isar
  /// fall back to a chunked slice of the unbounded read so no caller ever
  /// materializes more than one page at a time here.
  Stream<List<MediaModel>> _descendantPages(String oldPath) async* {
    final pager = _subtreePages;
    if (pager != null) {
      yield* pager(oldPath);
      return;
    }
    // NOTE: `yield*` would forward the delegate stream's errors straight to
    // our listener, bypassing any try/catch here. Iterate manually so a store
    // without native Isar (in-memory fakes) can fall back to a chunked read.
    final stream = _mediaDataSource.streamMediaUnderPath(oldPath);
    final iterator = StreamIterator<List<MediaModel>>(stream);
    var yieldedAny = false;
    try {
      while (await iterator.moveNext()) {
        yieldedAny = true;
        yield iterator.current;
      }
    } catch (e) {
      if (yieldedAny) {
        rethrow;
      }
      LoggingService.instance.warning(
        'Bounded subtree stream unavailable ($e); using chunked read',
      );
      final all = await _mediaDataSource.getMediaUnderPath(oldPath);
      for (var index = 0; index < all.length; index += descendantPageSize) {
        final end = (index + descendantPageSize).clamp(0, all.length);
        yield all.sublist(index, end);
      }
    }
  }

  String _rebase(String path, String oldRoot, String newRoot) {
    return p.join(newRoot, p.relative(path, from: oldRoot));
  }

  // MARK: favorites

  /// One typed snapshot for a whole transfer, keyed by type then id.
  ///
  /// Every favorite remap below reuses it instead of re-reading the full list
  /// (plus an `isFavorite` probe) per row. Callers update it in place as
  /// remaps land.
  Future<Map<String, FavoriteEntity>> _loadFavoriteSnapshot() async {
    try {
      final all = await _favoritesRepository.getFavorites();
      return <String, FavoriteEntity>{
        for (final favorite in all)
          '${favorite.itemType.name}:${favorite.itemId}': favorite,
      };
    } catch (e) {
      // Non-fatal: the transfer itself can still be reconciled, and a
      // stranded favorite is recoverable by re-favoriting.
      LoggingService.instance.warning('Failed to snapshot favorites: $e');
      return <String, FavoriteEntity>{};
    }
  }

  /// Carries a favorite over to a new id, keeping the original `addedAt` so the
  /// item does not jump to the top of the recently-favorited ordering.
  ///
  /// Reads only from [snapshot]: no per-row `isFavorite` or `getFavorites`
  /// calls. Each remap is isolated — one failure never aborts the rest — and
  /// the new entry is added before the old one is removed so a failure never
  /// strands the favorite. Batches are never removed-then-added as a whole.
  Future<void> _remapFavoriteWithSnapshot(
    Map<String, FavoriteEntity> snapshot, {
    required String oldId,
    required String newId,
    required FavoriteItemType type,
  }) async {
    if (oldId == newId) {
      return;
    }
    final oldKey = '${type.name}:$oldId';
    final existing = snapshot[oldKey];
    if (existing == null) {
      return;
    }
    final newKey = '${type.name}:$newId';
    if (snapshot.containsKey(newKey)) {
      // The destination is already favorited on its own: keep its entry
      // (addedAt/metadata) and drop only the stale mapping.
      try {
        await _favoritesRepository.removeFavorite(oldId);
        snapshot.remove(oldKey);
      } catch (e) {
        LoggingService.instance.warning(
          'Failed to carry favorite $oldId over to $newId: $e',
        );
      }
      return;
    }
    try {
      // Copy the metadata map so later mutations of one entry cannot leak
      // into the other through a shared reference.
      final copy = FavoriteEntity(
        itemId: newId,
        itemType: type,
        addedAt: existing.addedAt,
        metadata: existing.metadata == null
            ? null
            : Map<String, dynamic>.of(existing.metadata!),
      );
      await _favoritesRepository.addFavorites([copy]);
      try {
        await _favoritesRepository.removeFavorite(oldId);
      } catch (e) {
        LoggingService.instance.warning(
          'Failed to carry favorite $oldId over to $newId: $e',
        );
        snapshot[newKey] = copy;
        return;
      }
      snapshot.remove(oldKey);
      snapshot[newKey] = copy;
    } catch (e) {
      // Non-fatal: the transfer itself succeeded, and a stranded favorite is
      // recoverable by re-favoriting.
      LoggingService.instance.warning(
        'Failed to carry favorite $oldId over to $newId: $e',
      );
    }
  }

  // MARK: helpers

  Future<FileStat?> _statOrNull(String path) async {
    try {
      final statFile = _statFile;
      final stat = statFile != null
          ? await statFile(path)
          : await FileStat.stat(path);
      if (stat == null || stat.type == FileSystemEntityType.notFound) {
        return null;
      }
      return stat;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _beginAccess(String? bookmarkData) async {
    if (bookmarkData == null) {
      return null;
    }
    try {
      await _bookmarkService.startAccessingBookmark(bookmarkData);
      return bookmarkData;
    } catch (e) {
      // Aborting is load-bearing: proceeding without the destination scope
      // would stat the wrong files (or nothing at all) and reconcile rows
      // against them.
      LoggingService.instance.error(
        'Could not open security scope for the destination; aborting the '
        'reconcile: $e',
      );
      throw StateError(
        'Could not open security scope for the destination: $e',
      );
    }
  }

  Future<void> _endAccess(String? bookmarkData) async {
    if (bookmarkData == null) {
      return;
    }
    try {
      await _bookmarkService.stopAccessingBookmark(bookmarkData);
    } catch (e) {
      // Committed work must not be reported as failed because the scope
      // teardown threw (mirrors _endScan): log and keep the success.
      LoggingService.instance.warning(
        'Failed to release security scope after reconcile ($e); '
        'reconciled rows are kept',
      );
    }
  }

  MediaEntity _toEntity(MediaModel model) {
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
}

/// Stand-in for a [FileStat] we could not read, carrying only the two fields a
/// media id is derived from.
class _SyntheticStat implements FileStat {
  const _SyntheticStat(this.size, this.modified);

  @override
  final int size;

  @override
  final DateTime modified;

  @override
  DateTime get accessed => modified;

  @override
  DateTime get changed => modified;

  @override
  int get mode => 0;

  @override
  String modeString() => '';

  @override
  FileSystemEntityType get type => FileSystemEntityType.file;
}
