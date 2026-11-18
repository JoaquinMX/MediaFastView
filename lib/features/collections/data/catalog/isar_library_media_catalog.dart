import 'dart:async';
import 'dart:io';

import 'package:isar/isar.dart';
import 'package:path/path.dart' as p;

import 'package:media_fast_view/core/services/bookmark_service.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/collections/domain/catalog/collection_asset_revision.dart';
import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';

/// Keyset-paged view of profile-visible media already indexed in Isar.
class IsarLibraryMediaCatalog implements LibraryMediaCatalog {
  IsarLibraryMediaCatalog(this._database, {BookmarkService? bookmarks})
    : _bookmarks = bookmarks ?? BookmarkService.instance;

  final IsarDatabase _database;
  final BookmarkService _bookmarks;
  final List<StreamSubscription<void>> _subscriptions =
      <StreamSubscription<void>>[];

  int _generation = 0;
  bool _watching = false;

  /// Number of indexed bulk media reads issued through [resolvePaths].
  ///
  /// Each increment corresponds to one bounded `getAllByPath` batch against
  /// the real Isar `path` index. Tests observe these counters to assert the
  /// batched behavior without changing the public catalog contract.
  int bulkMediaReads = 0;

  /// Number of per-path single media reads issued through this catalog.
  ///
  /// [resolvePaths] performs none; the batched implementation replaced the
  /// previous per-path filter reads. Retained as a regression tripwire: it
  /// must remain zero for [resolvePaths].
  int singleMediaReads = 0;

  /// Number of directory storage reads issued through this catalog.
  int directoryReads = 0;

  /// Number of tag storage reads issued through this catalog.
  int tagReads = 0;

  /// Total storage reads observed through the counters above.
  int get totalStorageReads =>
      bulkMediaReads + singleMediaReads + directoryReads + tagReads;

  /// Resets the query counters observed by tests.
  void resetQueryCounts() {
    bulkMediaReads = 0;
    singleMediaReads = 0;
    directoryReads = 0;
    tagReads = 0;
  }

  Isar get _isar => _database.instance;

  @override
  int get generation => _generation;

  /// Stops collection watchers created by this catalog.
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    _watching = false;
  }

  @override
  Future<LibraryMediaPage> pageVisibleMedia({
    required String profileId,
    List<String> rootDirectoryIds = const <String>[],
    LibraryCatalogCursor? after,
    int limit = 256,
  }) async {
    await _ensureReady();
    final pathAccess = _CatalogPathAccess(_bookmarks);
    try {
      final startGeneration = _generation;
      final pageLimit = _boundedLimit(limit, maximum: 256);
      final roots = await _visibleRoots(profileId, rootDirectoryIds);
      if (roots.isEmpty) {
        return LibraryMediaPage(
          assets: const <LibraryCatalogAsset>[],
          nextCursor: null,
          hasMore: false,
          generation: startGeneration,
        );
      }

      final knownTagIds = await _tagIdsForProfile(profileId);
      final assets = <LibraryCatalogAsset>[];
      var scanCursor = after?.isarId;
      var hasMore = false;
      var exhausted = false;
      var scanned = 0;
      const maximumScannedRows = 4096;

      while (!exhausted && scanned < maximumScannedRows) {
        final remainingRows = maximumScannedRows - scanned;
        final batchLimit = remainingRows < 256 ? remainingRows : 256;
        final query = scanCursor == null
            ? _isar.collection<MediaCollection>().where().anyId()
            : _isar.collection<MediaCollection>().where().idGreaterThan(
                scanCursor,
              );
        final batch = await query.limit(batchLimit).findAll();
        if (batch.isEmpty) {
          exhausted = true;
          break;
        }

        for (final record in batch) {
          final visibleRoot = await _visibleRootForPath(
            record.path,
            roots,
            pathAccess,
          );
          if (visibleRoot == null) {
            scanCursor = record.id;
            scanned += 1;
            continue;
          }

          if (assets.length == pageLimit) {
            hasMore = true;
            exhausted = true;
            break;
          }

          assets.add(
            _toCatalogAsset(
              record,
              knownTagIds,
              bookmarkData: visibleRoot.bookmarkData,
            ),
          );
          scanCursor = record.id;
          scanned += 1;
        }

        if (exhausted) {
          break;
        }
        if (batch.length < batchLimit) {
          exhausted = true;
        }
      }
      if (!exhausted && scanned >= maximumScannedRows) {
        hasMore = true;
      }

      return LibraryMediaPage(
        assets: List<LibraryCatalogAsset>.unmodifiable(assets),
        nextCursor: scanCursor == null || (!hasMore && assets.isEmpty)
            ? null
            : LibraryCatalogCursor(scanCursor),
        hasMore: hasMore,
        generation: startGeneration,
      );
    } finally {
      await pathAccess.close();
    }
  }

  @override
  Future<Map<String, LibraryCatalogAsset>> resolveMediaIds({
    required String profileId,
    required Iterable<String> mediaIds,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    await _ensureReady();
    final pathAccess = _CatalogPathAccess(_bookmarks);
    try {
      final roots = await _visibleRoots(profileId, rootDirectoryIds);
      if (roots.isEmpty) {
        return const <String, LibraryCatalogAsset>{};
      }

      final knownTagIds = await _tagIdsForProfile(profileId);
      final distinctIds = _boundedDistinct(mediaIds);
      final records = <String, LibraryCatalogAsset>{};
      if (distinctIds.isEmpty) {
        return Map<String, LibraryCatalogAsset>.unmodifiable(records);
      }
      final fetched = await _isar.collection<MediaCollection>().getAll(<int>[
        for (final mediaId in distinctIds)
          mediaCollectionIdFromMediaId(mediaId),
      ]);
      for (var index = 0; index < distinctIds.length; index++) {
        final mediaId = distinctIds[index];
        final record = fetched[index];
        if (record == null || record.mediaId != mediaId) {
          continue;
        }
        final visibleRoot = await _visibleRootForPath(
          record.path,
          roots,
          pathAccess,
        );
        if (visibleRoot != null) {
          records[mediaId] = _toCatalogAsset(
            record,
            knownTagIds,
            bookmarkData: visibleRoot.bookmarkData,
          );
        }
      }
      return Map<String, LibraryCatalogAsset>.unmodifiable(records);
    } finally {
      await pathAccess.close();
    }
  }

  @override
  Future<Map<String, LibraryCatalogAsset>> resolvePaths({
    required String profileId,
    required Iterable<String> paths,
    List<String> rootDirectoryIds = const <String>[],
  }) async {
    await _ensureReady();
    final distinctInputs = _boundedDistinct(paths);
    if (distinctInputs.isEmpty) {
      return const <String, LibraryCatalogAsset>{};
    }
    final pathAccess = _CatalogPathAccess(_bookmarks);
    try {
      final roots = await _visibleRoots(profileId, rootDirectoryIds);
      if (roots.isEmpty) {
        return const <String, LibraryCatalogAsset>{};
      }

      final knownTagIds = await _tagIdsForProfile(profileId);
      final records = <String, LibraryCatalogAsset>{};
      final normalizedFor = <String, String>{};
      final normalizedKeys = <String>[];
      final seenNormalized = <String>{};
      for (final mediaPath in distinctInputs) {
        final normalizedPath = p.normalize(mediaPath);
        normalizedFor[mediaPath] = normalizedPath;
        if (seenNormalized.add(normalizedPath)) {
          normalizedKeys.add(normalizedPath);
        }
      }

      // Single bounded indexed bulk read for every distinct exact path.
      // The `path` index is case-insensitive, so exact case-sensitive
      // matches are filtered below before any lookup result is accepted.
      final exactByPath = await _fetchExactByPaths(normalizedKeys);

      final unresolved = <String>[];
      for (final mediaPath in distinctInputs) {
        final record = exactByPath[normalizedFor[mediaPath]];
        if (record == null) {
          unresolved.add(mediaPath);
          continue;
        }
        final visibleRoot = await _visibleRootForPath(
          record.path,
          roots,
          pathAccess,
        );
        if (visibleRoot != null) {
          records[mediaPath] = _toCatalogAsset(
            record,
            knownTagIds,
            bookmarkData: visibleRoot.bookmarkData,
          );
        } else {
          unresolved.add(mediaPath);
        }
      }

      // Alias candidates are batched and deduplicated into bounded indexed
      // reads. Physical-path proof, bookmark access lifetime,
      // overlapping-root precedence, and original request keys are preserved.
      if (unresolved.isNotEmpty) {
        final candidateKeys = <String>[];
        final seenCandidates = <String>{};
        final candidatesFor = <String, List<_AliasCandidate>>{};
        for (final mediaPath in unresolved) {
          if (records.containsKey(mediaPath)) {
            continue;
          }
          final normalizedPath = normalizedFor[mediaPath]!;
          final candidates = <_AliasCandidate>[];
          for (final root in roots) {
            final candidate = await pathAccess.pathUnderRoot(mediaPath, root);
            if (candidate == null || candidate == normalizedPath) {
              continue;
            }
            candidates.add(_AliasCandidate(root, candidate));
            if (seenCandidates.add(candidate)) {
              candidateKeys.add(candidate);
            }
          }
          if (candidates.isNotEmpty) {
            candidatesFor[mediaPath] = candidates;
          }
        }
        if (candidateKeys.isNotEmpty) {
          final candidateByPath = await _fetchExactByPaths(candidateKeys);
          for (final mediaPath in unresolved) {
            if (records.containsKey(mediaPath)) {
              continue;
            }
            final candidates = candidatesFor[mediaPath];
            if (candidates == null) {
              continue;
            }
            for (final candidate in candidates) {
              final record = candidateByPath[candidate.path];
              if (record == null) {
                continue;
              }
              final visibleRoot = await _visibleRootForPath(
                record.path,
                roots,
                pathAccess,
              );
              if (visibleRoot != null &&
                  await pathAccess.samePhysicalPathWithinRoot(
                    record.path,
                    mediaPath,
                    visibleRoot,
                  )) {
                records[mediaPath] = _toCatalogAsset(
                  record,
                  knownTagIds,
                  bookmarkData: visibleRoot.bookmarkData,
                );
                break;
              }
            }
          }
        }
      }
      // Preserve the original request key order in the returned map.
      final ordered = <String, LibraryCatalogAsset>{};
      for (final mediaPath in distinctInputs) {
        final asset = records[mediaPath];
        if (asset != null) {
          ordered[mediaPath] = asset;
        }
      }
      return Map<String, LibraryCatalogAsset>.unmodifiable(ordered);
    } finally {
      await pathAccess.close();
    }
  }

  @override
  Future<LibraryCatalogDirectoryResolution?> resolveDestinationDirectory({
    required String path,
    String? bookmarkData,
  }) async {
    await _ensureReady();
    final pathAccess = _CatalogPathAccess(_bookmarks);
    try {
      final normalizedPath = p.normalize(path);
      final canonicalDestination = await pathAccess.destinationPath(
        path,
        bookmarkData: bookmarkData,
      );
      final roots = await _isar
          .collection<DirectoryCollection>()
          .where()
          .anyId()
          .limit(4097)
          .findAll();
      if (roots.length > 4096) {
        return null;
      }

      LibraryCatalogDirectoryResolution? best;
      var bestDepth = -1;
      var bestLexicalMatch = false;
      for (final root in roots) {
        final normalizedRoot = p.normalize(root.path);
        final lexicalMatch = pathAccess.containsPath(
          normalizedRoot,
          normalizedPath,
        );
        final rootCanonical = await pathAccess.canonicalRoot(root);
        String? candidatePath;
        var isProven = false;

        if (canonicalDestination != null && rootCanonical != null) {
          if (!lexicalMatch && !pathAccess.requiresPhysicalProof(root)) {
            continue;
          }
          if (!pathAccess.containsPath(rootCanonical, canonicalDestination)) {
            continue;
          }
          candidatePath = p.normalize(
            p.join(
              root.path,
              p.relative(canonicalDestination, from: rootCanonical),
            ),
          );
          final candidateCanonical = await pathAccess.canonicalPath(
            candidatePath,
          );
          isProven = candidateCanonical == canonicalDestination;
        } else if (lexicalMatch && !pathAccess.requiresPhysicalProof(root)) {
          candidatePath = p.normalize(
            p.join(root.path, p.relative(normalizedPath, from: normalizedRoot)),
          );
          isProven = true;
        }

        if (!isProven || candidatePath == null) {
          continue;
        }
        final depth = p.split(rootCanonical ?? normalizedRoot).length;
        if (depth > bestDepth ||
            (depth == bestDepth && lexicalMatch && !bestLexicalMatch) ||
            (depth == bestDepth &&
                lexicalMatch == bestLexicalMatch &&
                (best == null || root.path.compareTo(best.rootPath) < 0))) {
          best = LibraryCatalogDirectoryResolution(
            path: candidatePath,
            rootPath: root.path,
          );
          bestDepth = depth;
          bestLexicalMatch = lexicalMatch;
        }
      }
      return best;
    } finally {
      await pathAccess.close();
    }
  }

  /// Fetches stored rows for [keys] through bounded indexed bulk reads.
  ///
  /// The `path` index is case-insensitive, so every index result is filtered
  /// back to a case-sensitive exact match before it is accepted.
  Future<Map<String, MediaCollection>> _fetchExactByPaths(
    List<String> keys,
  ) async {
    final byPath = <String, MediaCollection>{};
    for (var start = 0; start < keys.length; start += 256) {
      var end = start + 256;
      if (end > keys.length) {
        end = keys.length;
      }
      final chunk = keys.sublist(start, end);
      bulkMediaReads += 1;
      final fetched = await _isar.collection<MediaCollection>().getAllByPath(
        chunk,
      );
      for (var index = 0; index < chunk.length; index += 1) {
        final record = fetched[index];
        if (record == null) {
          continue;
        }
        if (p.normalize(record.path) != chunk[index]) {
          continue;
        }
        byPath.putIfAbsent(chunk[index], () => record);
      }
    }
    return byPath;
  }

  Future<void> _ensureReady() async {
    if (!_database.isOpen) {
      await _database.open();
    }
    if (_watching) {
      return;
    }
    _watching = true;
    _subscriptions.add(
      _isar.collection<MediaCollection>().watchLazy().listen((_) {
        _generation += 1;
      }),
    );
    _subscriptions.add(
      _isar.collection<DirectoryCollection>().watchLazy().listen((_) {
        _generation += 1;
      }),
    );
    _subscriptions.add(
      _isar.collection<TagCollection>().watchLazy().listen((_) {
        _generation += 1;
      }),
    );
  }

  Future<List<DirectoryCollection>> _visibleRoots(
    String profileId,
    List<String> selectedRootIds,
  ) async {
    directoryReads += 1;
    final roots = await _isar
        .collection<DirectoryCollection>()
        .filter()
        .profileIdsElementEqualTo(profileId)
        .findAll();
    roots.sort((left, right) {
      final leftHasBookmark = left.bookmarkData != null;
      final rightHasBookmark = right.bookmarkData != null;
      if (leftHasBookmark != rightHasBookmark) {
        return rightHasBookmark ? 1 : -1;
      }
      final leftDepth = p.split(p.normalize(left.path)).length;
      final rightDepth = p.split(p.normalize(right.path)).length;
      if (leftDepth != rightDepth) {
        return rightDepth.compareTo(leftDepth);
      }
      return left.directoryId.compareTo(right.directoryId);
    });
    if (selectedRootIds.isEmpty) {
      return roots;
    }
    final selected = selectedRootIds.toSet();
    return roots
        .where((root) => selected.contains(root.directoryId))
        .toList(growable: false);
  }

  Future<Set<String>> _tagIdsForProfile(String profileId) async {
    tagReads += 1;
    final tags = await _isar
        .collection<TagCollection>()
        .filter()
        .profileIdEqualTo(profileId)
        .findAll();
    return tags.map((tag) => tag.tagId).toSet();
  }

  LibraryCatalogAsset _toCatalogAsset(
    MediaCollection record,
    Set<String> knownTagIds, {
    required String? bookmarkData,
  }) {
    final tags = record.tagIds.where(knownTagIds.contains).toSet().toList()
      ..sort();
    return LibraryCatalogAsset(
      mediaId: record.mediaId,
      path: record.path,
      name: record.name,
      revision: collectionAssetRevision(
        size: record.size,
        lastModified: record.lastModified,
      ),
      type: record.type,
      size: record.size,
      lastModified: record.lastModified,
      cursor: LibraryCatalogCursor(record.id),
      directoryId: record.directoryId,
      tagIds: List<String>.unmodifiable(tags),
      bookmarkData: bookmarkData,
    );
  }

  Future<DirectoryCollection?> _visibleRootForPath(
    String mediaPath,
    List<DirectoryCollection> roots,
    _CatalogPathAccess pathAccess,
  ) async {
    for (final root in roots) {
      if (await pathAccess.isInsideRoot(mediaPath, root)) {
        return root;
      }
    }
    return null;
  }

  int _boundedLimit(int requested, {required int maximum}) {
    if (requested <= 0) {
      throw ArgumentError.value(requested, 'limit', 'Must be positive.');
    }
    return requested > maximum ? maximum : requested;
  }

  List<String> _boundedDistinct(Iterable<String> values) {
    final distinct = <String>{};
    for (final value in values) {
      distinct.add(value);
      if (distinct.length > 256) {
        throw ArgumentError('Catalog resolution is limited to 256 items.');
      }
    }
    return distinct.toList(growable: false);
  }
}

/// Holds bookmark scopes and canonical paths for one bounded catalog call.
class _CatalogPathAccess {
  _CatalogPathAccess(this._bookmarks);

  final BookmarkService _bookmarks;
  final Map<String, Future<String?>> _bookmarkPaths =
      <String, Future<String?>>{};
  final Map<String, Future<_ResolvedLibraryRoot?>> _roots =
      <String, Future<_ResolvedLibraryRoot?>>{};
  final Set<String> _activeBookmarks = <String>{};
  final Map<String, Future<String?>> _canonicalPaths =
      <String, Future<String?>>{};

  bool requiresPhysicalProof(DirectoryCollection root) =>
      Platform.isMacOS && root.bookmarkData != null;

  Future<bool> isInsideRoot(String mediaPath, DirectoryCollection root) async {
    final normalizedMedia = p.normalize(mediaPath);
    final normalizedRoot = p.normalize(root.path);
    final lexicalMatch = containsPath(normalizedRoot, normalizedMedia);
    if (!lexicalMatch && (!Platform.isMacOS || root.bookmarkData == null)) {
      return false;
    }

    final resolvedRoot = await _root(root);
    if (resolvedRoot == null) {
      return false;
    }
    final canonicalMedia = await canonicalPath(mediaPath);
    if (resolvedRoot.canonicalPath != null && canonicalMedia != null) {
      return containsPath(resolvedRoot.canonicalPath!, canonicalMedia);
    }
    if (requiresPhysicalProof(root)) {
      return false;
    }
    return lexicalMatch;
  }

  Future<String?> pathUnderRoot(
    String inputPath,
    DirectoryCollection root,
  ) async {
    final normalizedInput = p.normalize(inputPath);
    final normalizedRoot = p.normalize(root.path);
    if (containsPath(normalizedRoot, normalizedInput)) {
      return null;
    }
    if (!Platform.isMacOS || root.bookmarkData == null) {
      return null;
    }
    final resolvedRoot = await _root(root);
    final canonicalInput = await canonicalPath(inputPath);
    if (resolvedRoot?.canonicalPath == null || canonicalInput == null) {
      return null;
    }
    if (!containsPath(resolvedRoot!.canonicalPath!, canonicalInput)) {
      return null;
    }
    final candidate = p.normalize(
      p.join(
        root.path,
        p.relative(canonicalInput, from: resolvedRoot.canonicalPath!),
      ),
    );
    final candidateCanonical = await canonicalPath(candidate);
    return candidateCanonical == canonicalInput ? candidate : null;
  }

  Future<bool> samePhysicalPathWithinRoot(
    String firstPath,
    String secondPath,
    DirectoryCollection root,
  ) async {
    final resolvedRoot = await _root(root);
    if (resolvedRoot?.canonicalPath == null) {
      return false;
    }
    final firstCanonical = await canonicalPath(firstPath);
    final secondCanonical = await canonicalPath(secondPath);
    if (firstCanonical == null || secondCanonical == null) {
      return false;
    }
    return firstCanonical == secondCanonical &&
        containsPath(resolvedRoot!.canonicalPath!, firstCanonical);
  }

  Future<String?> destinationPath(
    String path, {
    required String? bookmarkData,
  }) async {
    if (!Platform.isMacOS || bookmarkData == null) {
      return canonicalPath(path);
    }
    final bookmarkedPath = await _bookmarkPath(bookmarkData);
    if (bookmarkedPath == null) {
      return null;
    }
    final canonicalBookmark = await canonicalPath(bookmarkedPath);
    final canonicalDestination = await canonicalPath(path);
    if (canonicalBookmark == null || canonicalDestination == null) {
      return null;
    }
    return containsPath(canonicalBookmark, canonicalDestination)
        ? canonicalDestination
        : null;
  }

  Future<String?> canonicalRoot(DirectoryCollection root) async =>
      (await _root(root))?.canonicalPath;

  Future<String?> canonicalPath(String path) {
    final normalized = p.normalize(path);
    return _canonicalPaths.putIfAbsent(
      normalized,
      () => _resolveCanonicalPath(normalized),
    );
  }

  Future<void> close() async {
    for (final bookmarkData in _activeBookmarks) {
      try {
        await _bookmarks.stopAccessingBookmark(bookmarkData);
      } catch (_) {
        // A failed stop must not mask the catalog result.
      }
    }
    _activeBookmarks.clear();
  }

  Future<_ResolvedLibraryRoot?> _root(DirectoryCollection root) {
    return _roots.putIfAbsent(root.directoryId, () => _resolveRoot(root));
  }

  Future<_ResolvedLibraryRoot?> _resolveRoot(DirectoryCollection root) async {
    if (Platform.isMacOS && root.bookmarkData != null) {
      final bookmarkedPath = await _bookmarkPath(root.bookmarkData!);
      if (bookmarkedPath == null) {
        return null;
      }
      final storedCanonical = await canonicalPath(root.path);
      final bookmarkCanonical = await canonicalPath(bookmarkedPath);
      if (storedCanonical == null ||
          bookmarkCanonical == null ||
          storedCanonical != bookmarkCanonical) {
        return null;
      }
      return _ResolvedLibraryRoot(storedCanonical);
    }
    final canonical = await canonicalPath(root.path);
    return _ResolvedLibraryRoot(canonical);
  }

  Future<String?> _bookmarkPath(String bookmarkData) {
    return _bookmarkPaths.putIfAbsent(bookmarkData, () async {
      try {
        final path = await _bookmarks.startAccessingBookmark(bookmarkData);
        _activeBookmarks.add(bookmarkData);
        return p.normalize(path);
      } catch (_) {
        return null;
      }
    });
  }

  Future<String?> _resolveCanonicalPath(String path) async {
    try {
      final type = await FileSystemEntity.type(path, followLinks: true);
      if (type == FileSystemEntityType.notFound) {
        return null;
      }
      final resolved = type == FileSystemEntityType.directory
          ? await Directory(path).resolveSymbolicLinks()
          : await File(path).resolveSymbolicLinks();
      return p.normalize(resolved);
    } catch (_) {
      return null;
    }
  }

  bool containsPath(String parent, String child) {
    final normalizedParent = p.normalize(parent);
    final normalizedChild = p.normalize(child);
    return normalizedParent == normalizedChild ||
        p.isWithin(normalizedParent, normalizedChild);
  }
}

class _ResolvedLibraryRoot {
  const _ResolvedLibraryRoot(this.canonicalPath);

  final String? canonicalPath;
}

/// One deduplicated alias lookup preserving overlapping-root precedence.
class _AliasCandidate {
  const _AliasCandidate(this.root, this.path);

  final DirectoryCollection root;
  final String path;
}
