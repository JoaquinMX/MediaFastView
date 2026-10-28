import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:media_fast_view/features/collections/domain/catalog/library_media_catalog.dart';
import 'package:media_fast_view/features/collections/domain/entities/collection_asset.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

const int _collectionSelectionBatchSize = 256;
const int _legacyMaterializationLimit = 512;
const Duration _staleStageAge = Duration(days: 7);
const String _stageNamespace = 'collection_save_snapshots';
const String _stageFilePrefix = 'collection_selection_';

/// Minimal identity retained while selecting files for an existing collection.
final class CollectionMemberSelectionIdentity {
  const CollectionMemberSelectionIdentity({
    required this.mediaId,
    required this.path,
    required this.revision,
  });

  final String mediaId;
  final String path;
  final String revision;
}

/// Identity-only selection state for adding library files to a collection.
final class CollectionMemberSelection {
  final Map<String, CollectionMemberSelectionIdentity> _identities =
      <String, CollectionMemberSelectionIdentity>{};

  int get length => _identities.length;

  bool get isEmpty => _identities.isEmpty;

  bool containsPath(String path) => _identities.containsKey(p.normalize(path));

  /// Removes every selected identity.
  void clear() => _identities.clear();

  /// Adds or removes the file while retaining only its stable identity tuple.
  void toggle(LibraryCatalogAsset asset) {
    final key = p.normalize(asset.path);
    if (_identities.containsKey(key)) {
      _identities.remove(key);
    } else {
      _identities[key] = CollectionMemberSelectionIdentity(
        mediaId: asset.mediaId,
        path: asset.path,
        revision: asset.revision,
      );
    }
  }

  /// Freezes the current identity selection before asynchronous work begins.
  CollectionMemberSelectionSnapshot freeze() =>
      CollectionMemberSelectionSnapshot(_identities.values);
}

/// Frozen minimal identities for bounded explicit-member resolution.
final class CollectionMemberSelectionSnapshot {
  CollectionMemberSelectionSnapshot(
    Iterable<CollectionMemberSelectionIdentity> identities,
  ) : identities = List<CollectionMemberSelectionIdentity>.unmodifiable(
        identities,
      );

  static const int pageSize = 256;

  final List<CollectionMemberSelectionIdentity> identities;

  int get length => identities.length;

  /// Resolves fresh catalog metadata a page at a time for atomic persistence.
  Stream<ManualCollectionSavePage> currentAssetPages({
    required LibraryMediaCatalog catalog,
    required String profileId,
    required bool Function() isSnapshotCurrent,
  }) async* {
    for (var offset = 0; offset < identities.length; offset += pageSize) {
      if (!isSnapshotCurrent()) {
        throw StateError('The library changed after this selection was shown.');
      }
      final end = (offset + pageSize).clamp(0, identities.length);
      final batch = identities.sublist(offset, end);
      final currentByMediaId = await catalog.resolveMediaIds(
        profileId: profileId,
        mediaIds: batch.map((identity) => identity.mediaId),
      );
      if (!isSnapshotCurrent()) {
        throw StateError('The library changed after this selection was shown.');
      }

      final assets = <CollectionAsset>[];
      for (final identity in batch) {
        final current = currentByMediaId[identity.mediaId];
        if (current == null ||
            current.mediaId != identity.mediaId ||
            p.normalize(current.path) != p.normalize(identity.path) ||
            current.revision != identity.revision) {
          throw StateError(
            'A selected file changed or is no longer visible in this profile. '
            'Reload the list and select it again.',
          );
        }
        assets.add(
          CollectionAsset(
            mediaId: current.mediaId,
            path: current.path,
            revision: current.revision,
            type: current.type,
            size: current.size,
            lastModified: current.lastModified,
            directoryId: current.directoryId,
            tagIds: current.tagIds,
            bookmarkData: current.bookmarkData,
          ),
        );
      }
      yield ManualCollectionSavePage(assets: assets);
    }
  }
}

/// One file in a snapshot of the user's selected or displayed results.
final class CollectionSelectionItem {
  const CollectionSelectionItem(this.media, {this.timestampMs});

  final MediaEntity media;

  /// Optional supporting moment; membership always represents the whole file.
  final int? timestampMs;
}

/// A frozen selection resolved against the current profile's library.
///
/// Small snapshots retain the compatibility [assets] list. Staged snapshots
/// retain only [previewAssets] and expose all files through [assetPages].
final class CollectionSelectionSnapshot {
  factory CollectionSelectionSnapshot({
    required Iterable<CollectionAsset> assets,
    required Map<String, int> timestampsByPath,
    required String provenance,
    required int excludedCount,
    required bool displayedResults,
    int? resultLimit,
  }) {
    final frozenAssets = List<CollectionAsset>.unmodifiable(assets);
    return CollectionSelectionSnapshot._materialized(
      assets: frozenAssets,
      timestampsByPath: timestampsByPath,
      provenance: provenance,
      excludedCount: excludedCount,
      displayedResults: displayedResults,
      resultLimit: resultLimit,
    );
  }

  CollectionSelectionSnapshot._materialized({
    required this.assets,
    required Map<String, int> timestampsByPath,
    required this.provenance,
    required this.excludedCount,
    required this.displayedResults,
    required this.resultLimit,
  }) : timestampsByPath = Map<String, int>.unmodifiable(timestampsByPath),
       previewAssets = List<CollectionAsset>.unmodifiable(assets.take(4)),
       assetCount = assets.length,
       _stage = null,
       _catalog = null,
       _profileId = null,
       _catalogGeneration = null;

  CollectionSelectionSnapshot._paged({
    required List<CollectionAsset> previewAssets,
    required this.assetCount,
    required this.provenance,
    required this.excludedCount,
    required this.displayedResults,
    required this.resultLimit,
    required _CollectionSelectionStage stage,
    required LibraryMediaCatalog catalog,
    required String profileId,
    required int catalogGeneration,
  }) : assets = List<CollectionAsset>.unmodifiable(previewAssets),
       previewAssets = List<CollectionAsset>.unmodifiable(previewAssets),
       timestampsByPath = const <String, int>{},
       _stage = stage,
       _catalog = catalog,
       _profileId = profileId,
       _catalogGeneration = catalogGeneration;

  /// Materialized assets for legacy small snapshots, or the four-file preview.
  ///
  /// Large saves should use [assetCount] and [assetPages] instead of assuming
  /// this list represents every selected file.
  final List<CollectionAsset> assets;
  final List<CollectionAsset> previewAssets;
  final Map<String, int> timestampsByPath;
  final String provenance;
  final int excludedCount;
  final bool displayedResults;
  final int? resultLimit;
  final int assetCount;

  final _CollectionSelectionStage? _stage;
  final LibraryMediaCatalog? _catalog;
  final String? _profileId;
  final int? _catalogGeneration;
  bool _disposed = false;

  /// Whether the catalog still has the generation captured by this snapshot.
  bool get isSnapshotCurrent =>
      _catalog == null || _catalog.generation == _catalogGeneration;

  /// Replays bounded save pages and rejects catalog changes since preview.
  Stream<ManualCollectionSavePage> assetPages() async* {
    if (_disposed) {
      throw StateError('The selection snapshot has already been disposed.');
    }
    if (_stage case final stage?) {
      await for (final page in stage.readPages()) {
        yield await _verifyCurrent(page);
      }
      return;
    }

    for (var start = 0; start < assets.length; start += 256) {
      final end = (start + 256).clamp(0, assets.length);
      final pageAssets = assets.sublist(start, end);
      final pageTimestamps = <String, int>{
        for (final asset in pageAssets)
          if (timestampsByPath[asset.path] case final timestamp?)
            asset.path: timestamp,
      };
      yield await _verifyCurrent(
        ManualCollectionSavePage(
          assets: pageAssets,
          videoTimestampMillisecondsByPath: pageTimestamps,
        ),
      );
    }
  }

  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    await _stage?.dispose();
  }

  Future<ManualCollectionSavePage> _verifyCurrent(
    ManualCollectionSavePage page,
  ) async {
    final catalog = _catalog;
    final profileId = _profileId;
    final catalogGeneration = _catalogGeneration;
    if (catalog == null || profileId == null || catalogGeneration == null) {
      return page;
    }
    if (!isSnapshotCurrent) {
      throw StateError('The library changed after this selection was shown.');
    }

    final current = await catalog.resolvePaths(
      profileId: profileId,
      paths: page.assets.map((asset) => asset.path),
    );
    if (!isSnapshotCurrent) {
      throw StateError('The library changed after this selection was shown.');
    }
    for (final asset in page.assets) {
      final resolved = current[asset.path];
      if (resolved == null || !_matchesAsset(asset, resolved)) {
        throw StateError(
          'A selected file changed or is no longer visible to this profile.',
        );
      }
    }
    return page;
  }

  bool _matchesAsset(CollectionAsset asset, LibraryCatalogAsset current) =>
      p.normalize(asset.path) == p.normalize(current.path) &&
      asset.mediaId == current.mediaId &&
      asset.revision == current.revision &&
      asset.type == current.type &&
      asset.size == current.size &&
      asset.lastModified.isAtSameMomentAs(current.lastModified) &&
      asset.directoryId == current.directoryId &&
      asset.bookmarkData == current.bookmarkData;
}

/// Resolves bounded batches without searching again or retaining query assets.
final class CollectionSelectionResolver {
  CollectionSelectionResolver(
    this._catalog, {
    Future<Directory> Function()? temporaryDirectoryProvider,
  }) : _temporaryDirectoryProvider =
           temporaryDirectoryProvider ?? getTemporaryDirectory;

  final LibraryMediaCatalog _catalog;
  final Future<Directory> Function() _temporaryDirectoryProvider;

  /// Compatibility resolver that returns a materialized list.
  Future<CollectionSelectionSnapshot> resolve({
    required String profileId,
    required Iterable<CollectionSelectionItem> items,
    required String source,
    bool partialResults = false,
    bool displayedResults = false,
    int? resultLimit,
  }) => _resolve(
    profileId: profileId,
    items: items,
    source: source,
    partialResults: partialResults,
    displayedResults: displayedResults,
    resultLimit: resultLimit,
    allowStaging: false,
  );

  /// Resolves large selections into a disposable app-temporary paged snapshot.
  Future<CollectionSelectionSnapshot> resolveForSave({
    required String profileId,
    required Iterable<CollectionSelectionItem> items,
    required String source,
    bool partialResults = false,
    bool displayedResults = false,
    int? resultLimit,
  }) => _resolve(
    profileId: profileId,
    items: items,
    source: source,
    partialResults: partialResults,
    displayedResults: displayedResults,
    resultLimit: resultLimit,
    allowStaging: true,
  );

  Future<CollectionSelectionSnapshot> _resolve({
    required String profileId,
    required Iterable<CollectionSelectionItem> items,
    required String source,
    required bool partialResults,
    required bool displayedResults,
    required int? resultLimit,
    required bool allowStaging,
  }) async {
    // Freeze only normalized path/timestamp identities before the first await.
    final identities = <_SelectionIdentity>[];
    final seenInputPaths = <String>{};
    for (final item in items) {
      final normalizedPath = p.normalize(item.media.path);
      if (seenInputPaths.add(normalizedPath)) {
        identities.add(_SelectionIdentity(normalizedPath, item.timestampMs));
      }
    }
    seenInputPaths.clear();

    final catalogGeneration = _catalog.generation;
    final shouldStage =
        allowStaging && identities.length > _legacyMaterializationLimit;
    final stage = shouldStage
        ? await _CollectionSelectionStage.create(_temporaryDirectoryProvider)
        : null;
    final assets = <CollectionAsset>[];
    final previewAssets = <CollectionAsset>[];
    final evidence = <String, int>{};
    final seenResolvedPaths = <String>{};
    var excluded = 0;
    var resolvedCount = 0;

    try {
      for (
        var start = 0;
        start < identities.length;
        start += _collectionSelectionBatchSize
      ) {
        if (_catalog.generation != catalogGeneration) {
          throw StateError('The library changed while this selection loaded.');
        }
        final end = (start + _collectionSelectionBatchSize).clamp(
          0,
          identities.length,
        );
        final batch = identities.sublist(start, end);
        final indexed = await _catalog.resolvePaths(
          profileId: profileId,
          paths: batch.map((identity) => identity.path),
        );
        if (_catalog.generation != catalogGeneration) {
          throw StateError('The library changed while this selection loaded.');
        }

        for (final identity in batch) {
          final current = indexed[identity.path];
          if (current == null ||
              (current.type != MediaType.image &&
                  current.type != MediaType.video)) {
            excluded += 1;
            continue;
          }
          final normalizedResolvedPath = p.normalize(current.path);
          if (!seenResolvedPaths.add(normalizedResolvedPath)) {
            continue;
          }
          final asset = CollectionAsset(
            mediaId: current.mediaId,
            path: current.path,
            revision: current.revision,
            type: current.type,
            size: current.size,
            lastModified: current.lastModified,
            bookmarkData: current.bookmarkData,
            directoryId: current.directoryId,
            tagIds: current.tagIds,
          );
          final inputTimestamp = identity.timestampMs;
          final timestamp =
              current.type == MediaType.video &&
                  inputTimestamp != null &&
                  inputTimestamp >= 0
              ? inputTimestamp
              : null;
          if (previewAssets.length < 4) {
            previewAssets.add(asset);
          }
          if (timestamp != null && stage == null) {
            evidence[current.path] = timestamp;
          }
          if (stage == null) {
            assets.add(asset);
          } else {
            await stage.append(asset, timestamp);
          }
          resolvedCount += 1;
        }
      }

      if (_catalog.generation != catalogGeneration) {
        throw StateError('The library changed while this selection loaded.');
      }
      final provenance =
          '$source${partialResults ? ' · Saved from partial results' : ''}';
      if (stage == null) {
        return CollectionSelectionSnapshot(
          assets: assets,
          timestampsByPath: evidence,
          provenance: provenance,
          excludedCount: excluded,
          displayedResults: displayedResults,
          resultLimit: resultLimit,
        );
      }
      await stage.finishWriting();
      return CollectionSelectionSnapshot._paged(
        previewAssets: previewAssets,
        assetCount: resolvedCount,
        provenance: provenance,
        excludedCount: excluded,
        displayedResults: displayedResults,
        resultLimit: resultLimit,
        stage: stage,
        catalog: _catalog,
        profileId: profileId,
        catalogGeneration: catalogGeneration,
      );
    } catch (_) {
      await stage?.dispose();
      rethrow;
    }
  }
}

final class _SelectionIdentity {
  const _SelectionIdentity(this.path, this.timestampMs);

  final String path;
  final int? timestampMs;
}

final class _CollectionSelectionStage {
  _CollectionSelectionStage(this._file);

  final File _file;
  RandomAccessFile? _writer;
  bool _writingFinished = false;
  bool _disposed = false;

  static Future<_CollectionSelectionStage> create(
    Future<Directory> Function() temporaryDirectoryProvider,
  ) async {
    final temporaryDirectory = await temporaryDirectoryProvider();
    final stageDirectory = Directory(
      p.join(temporaryDirectory.path, _stageNamespace),
    );
    await stageDirectory.create(recursive: true);
    await _removeStaleStages(stageDirectory);

    final random = Random.secure();
    for (var attempt = 0; attempt < 5; attempt += 1) {
      final suffix = List<int>.generate(
        12,
        (_) => random.nextInt(256),
        growable: false,
      ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();
      final file = File(
        p.join(
          stageDirectory.path,
          '$_stageFilePrefix${DateTime.now().microsecondsSinceEpoch}_$suffix.jsonl',
        ),
      );
      try {
        await file.create(exclusive: true);
        return _CollectionSelectionStage(file);
      } on FileSystemException {
        if (attempt == 4) {
          rethrow;
        }
      }
    }
    throw StateError('Could not create a temporary selection snapshot.');
  }

  Future<void> append(CollectionAsset asset, int? timestampMs) async {
    if (_disposed || _writingFinished) {
      throw StateError('The selection snapshot is no longer writable.');
    }
    _writer ??= await _file.open(mode: FileMode.append);
    final payload = <String, Object?>{
      'mediaId': asset.mediaId,
      'path': asset.path,
      'revision': asset.revision,
      'type': asset.type.name,
      'size': asset.size,
      'lastModified': asset.lastModified.toIso8601String(),
      'directoryId': asset.directoryId,
      'tagIds': asset.tagIds,
      if (asset.bookmarkData != null) 'bookmarkData': asset.bookmarkData,
      if (timestampMs != null) 'timestampMs': timestampMs,
    };
    await _writer!.writeString('${jsonEncode(payload)}\n');
  }

  Future<void> finishWriting() async {
    if (_writingFinished) {
      return;
    }
    await _writer?.flush();
    await _writer?.close();
    _writer = null;
    _writingFinished = true;
  }

  Stream<ManualCollectionSavePage> readPages() async* {
    if (!_writingFinished || _disposed) {
      throw StateError('The selection snapshot is not available.');
    }
    final assets = <CollectionAsset>[];
    final timestamps = <String, int>{};
    await for (final line
        in _file
            .openRead()
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      if (line.isEmpty) {
        continue;
      }
      final decoded = jsonDecode(line) as Map<String, dynamic>;
      final asset = _decodeAsset(decoded);
      assets.add(asset);
      if (decoded['timestampMs'] case final int timestamp) {
        timestamps[asset.path] = timestamp;
      }
      if (assets.length == _collectionSelectionBatchSize) {
        yield ManualCollectionSavePage(
          assets: assets,
          videoTimestampMillisecondsByPath: timestamps,
        );
        assets.clear();
        timestamps.clear();
      }
    }
    if (assets.isNotEmpty) {
      yield ManualCollectionSavePage(
        assets: assets,
        videoTimestampMillisecondsByPath: timestamps,
      );
    }
  }

  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    await _writer?.close();
    _writer = null;
    if (await _file.exists()) {
      await _file.delete();
    }
  }

  static Future<void> _removeStaleStages(Directory directory) async {
    final staleBefore = DateTime.now().subtract(_staleStageAge);
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File ||
          !p.basename(entity.path).startsWith(_stageFilePrefix) ||
          !entity.path.endsWith('.jsonl')) {
        continue;
      }
      try {
        if ((await entity.stat()).modified.isBefore(staleBefore)) {
          await entity.delete();
        }
      } on FileSystemException {
        // A stale orphan is best-effort cleanup; it never blocks a new save.
      }
    }
  }

  CollectionAsset _decodeAsset(Map<String, dynamic> data) => CollectionAsset(
    mediaId: data['mediaId'] as String,
    path: data['path'] as String,
    revision: data['revision'] as String,
    type: MediaType.values.byName(data['type'] as String),
    size: data['size'] as int,
    lastModified: DateTime.parse(data['lastModified'] as String),
    directoryId: data['directoryId'] as String,
    tagIds: (data['tagIds'] as List<dynamic>).cast<String>(),
    bookmarkData: data['bookmarkData'] as String?,
  );
}
