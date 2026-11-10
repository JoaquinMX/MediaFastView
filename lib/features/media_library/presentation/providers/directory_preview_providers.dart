import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../../core/services/bookmark_service.dart';
import '../../../../core/services/file_service.dart';
import '../../../../core/utils/file_utils.dart';
import '../../../../shared/providers/repository_providers.dart';
import '../../../../shared/providers/settings_providers.dart';
import '../../../../shared/utils/bookmark_resolver.dart';
import '../../../../shared/utils/directory_id_utils.dart';
import '../../../../shared/utils/media_id_utils.dart';
import '../../../thumbnails/data/thumbnail_disk_cache.dart';
import '../../../thumbnails/domain/thumbnail_request.dart';
import '../../../thumbnails/presentation/thumbnail_providers.dart';
import '../../domain/entities/directory_cover_entity.dart';
import '../../domain/entities/media_entity.dart';
import '../models/directory_preview.dart';
import 'directory_cover_providers.dart';
import 'directory_preview_catalog_invalidator.dart';

const Duration _previewProviderKeepAliveDuration = Duration(milliseconds: 500);
const int _directoryPreviewLimit = 5;
const int _videoProbeLimit = 50;

/// Maximum simultaneous directory-catalog builds across the process.
///
/// Grids mount dozens of tiles at once; without a bound every tile would scan
/// the filesystem and probe the disk cache concurrently. Builds beyond the
/// bound wait in FIFO order, and queued builds are cancelled when their
/// provider is disposed before a permit becomes available.
const int directoryPreviewCatalogMaxConcurrency = 4;

/// Cancellation token for one catalog build.
///
/// Cancelled by `ref.onDispose`, so queued or in-flight work stops touching
/// the filesystem, the disk cache, and security-scoped bookmarks once the last
/// listener goes away.
class _PreviewBuildToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  void onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void cancel() {
    if (_cancelled) {
      return;
    }
    _cancelled = true;
    final listeners = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      try {
        listener();
      } catch (_) {
        // Listener cleanup must not break disposal.
      }
    }
  }
}

class _PreviewWorkGate {
  static int _permits = directoryPreviewCatalogMaxConcurrency;
  static final Queue<Completer<bool>> _waiters = Queue<Completer<bool>>();

  /// Acquires a build permit in FIFO order.
  ///
  /// Returns false when [token] is cancelled while queued, in which case no
  /// permit is held and the caller must not call [release].
  static Future<bool> acquire(_PreviewBuildToken token) async {
    if (token.isCancelled) {
      return false;
    }
    if (_waiters.isEmpty && _permits > 0) {
      _permits -= 1;
      return true;
    }
    // The completer carries whether a permit was transferred: [release]
    // completes with true, while a queued cancellation completes with false
    // so a transferred permit is never mistaken for pool capacity (or leaked).
    final waiter = Completer<bool>();
    var cancelledWhileQueued = false;
    void cancelWaiter() {
      if (_waiters.remove(waiter)) {
        cancelledWhileQueued = true;
        if (!waiter.isCompleted) {
          waiter.complete(false);
        }
      }
    }

    _waiters.add(waiter);
    token.onCancel(cancelWaiter);
    final transferred = await waiter.future;
    if (token.isCancelled || !transferred) {
      if (transferred && !cancelledWhileQueued) {
        // A permit was transferred by [release] before the cancellation
        // landed; hand it on instead of leaking it.
        release();
      }
      return false;
    }
    return true;
  }

  /// Returns a permit, handing it directly to the oldest live waiter.
  static void release() {
    while (_waiters.isNotEmpty) {
      final next = _waiters.removeFirst();
      if (!next.isCompleted) {
        next.complete(true);
        return;
      }
    }
    _permits += 1;
    assert(_permits <= directoryPreviewCatalogMaxConcurrency);
  }
}

void _configurePreviewProviderKeepAlive(Ref ref) {
  final keepAliveLink = ref.keepAlive();
  Timer? disposeTimer;

  ref.onCancel(() {
    disposeTimer = Timer(
      _previewProviderKeepAliveDuration,
      keepAliveLink.close,
    );
  });

  ref.onResume(() {
    disposeTimer?.cancel();
    disposeTimer = null;
  });

  ref.onDispose(() {
    disposeTimer?.cancel();
    disposeTimer = null;
  });
}

/// Identifies one directory catalog and the bookmark that directly covers it.
///
/// The value type has structural equality so equal queries share one
/// auto-disposed catalog rather than scanning the same directory repeatedly.
class DirectoryPreviewCatalogQuery {
  const DirectoryPreviewCatalogQuery({
    required this.directoryPath,
    this.bookmarkData,
  });

  final String directoryPath;
  final String? bookmarkData;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is DirectoryPreviewCatalogQuery &&
            directoryPath == other.directoryPath &&
            bookmarkData == other.bookmarkData;
  }

  @override
  int get hashCode => Object.hash(directoryPath, bookmarkData);
}

/// Minimal bookmark access seam for catalog scans and focused tests.
abstract interface class DirectoryPreviewBookmarkAccess {
  Future<String> startAccessingBookmark(String bookmarkData);

  Future<void> stopAccessingBookmark(String bookmarkData);
}

class _DirectoryPreviewBookmarkServiceAccess
    implements DirectoryPreviewBookmarkAccess {
  const _DirectoryPreviewBookmarkServiceAccess(this._bookmarkService);

  final BookmarkService _bookmarkService;

  @override
  Future<String> startAccessingBookmark(String bookmarkData) {
    return _bookmarkService.startAccessingBookmark(bookmarkData);
  }

  @override
  Future<void> stopAccessingBookmark(String bookmarkData) {
    return _bookmarkService.stopAccessingBookmark(bookmarkData);
  }
}

final directoryPreviewBookmarkAccessProvider =
    Provider<DirectoryPreviewBookmarkAccess>((ref) {
      return _DirectoryPreviewBookmarkServiceAccess(
        ref.watch(bookmarkServiceProvider),
      );
    });

/// Resolves a directory's inherited bookmark from the deepest tracked root.
///
/// Security-scoped access only exists on Apple platforms. Avoiding the library
/// root lookup elsewhere keeps plain filesystem browsing cheap and makes the
/// provider a no-op on unsupported platforms.
final directoryPreviewInheritedBookmarkProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, directoryPath) async {
      if (!Platform.isMacOS && !Platform.isIOS) {
        return null;
      }
      final directories = await ref.watch(
        thumbnailLibraryDirectoriesProvider.future,
      );
      return resolveBookmarkForPath(directoryPath, directories);
    });

/// Resolves the shared, bounded preview catalog for a directory.
///
/// No preview image is decoded here. Automatic image entries are handed to the
/// existing thumbnail widgets later, while automatic videos are represented
/// only when a medium cached frame already exists. This prevents browsing from
/// starting video thumbnail generation.
final directoryPreviewCatalogProvider = FutureProvider.autoDispose
    .family<DirectoryPreviewCatalog, DirectoryPreviewCatalogQuery>((
      ref,
      query,
    ) async {
      _configurePreviewProviderKeepAlive(ref);
      ref.watch(directoryPreviewCatalogInvalidatorProvider);
      ref.watch(
        directoryPreviewCatalogPathRevisionProvider(query.directoryPath),
      );

      final customCover = await ref.watch(
        directoryCoverProvider(query.directoryPath).future,
      );
      if (customCover?.mode == DirectoryCoverMode.none) {
        return const DirectoryPreviewCatalog(previews: <DirectoryPreview>[]);
      }

      final buildToken = _PreviewBuildToken();
      ref.onDispose(buildToken.cancel);
      final permitAcquired = await _PreviewWorkGate.acquire(buildToken);
      if (!permitAcquired) {
        // Disposed while queued: never touch the filesystem or bookmarks.
        // The empty catalog is discarded with the provider. No permit is
        // held on this path, so nothing is released.
        return const DirectoryPreviewCatalog(previews: <DirectoryPreview>[]);
      }
      // The permit is held from here on: enter try/finally BEFORE the
      // cancellation re-check so a cancel landing between handover and the
      // check returns through the guarded region and still releases the
      // permit (check-then-act inside the guarded region). Without this, 4
      // such races permanently exhaust the static gate and all thumbnails
      // stop until restart.
      try {
        if (buildToken.isCancelled) {
          return const DirectoryPreviewCatalog(
            previews: <DirectoryPreview>[],
          );
        }
        return await _buildCatalog(
          ref,
          query,
          customCover: customCover,
          buildToken: buildToken,
        );
      } finally {
        _PreviewWorkGate.release();
      }
    });

/// Selects the first preview for existing single-preview callers.
///
/// New code should consume [directoryPreviewCatalogProvider] so card, popup,
/// and carousel surfaces share a single resolution and ordering policy.
final directoryPreviewProvider = FutureProvider.autoDispose
    .family<DirectoryPreview?, String>((ref, directoryPath) async {
      final catalog = await ref.watch(
        directoryPreviewCatalogProvider(
          DirectoryPreviewCatalogQuery(directoryPath: directoryPath),
        ).future,
      );
      return catalog.primaryPreview ??
          (catalog.hasStaleCustomCover ? const DirectoryEmptyPreview() : null);
    });

/// Builds the legacy five-item hover strip from the shared catalog.
///
/// Retained until the strip is replaced by the interactive carousel. It no
/// longer scans separately, so cards and the Tags popup always agree.
final directoryPreviewStripProvider = FutureProvider.autoDispose
    .family<DirectoryPreviewResolutionList, String>((ref, directoryPath) async {
      final catalog = await ref.watch(
        directoryPreviewCatalogProvider(
          DirectoryPreviewCatalogQuery(directoryPath: directoryPath),
        ).future,
      );
      return DirectoryPreviewResolutionList(
        previews: catalog.previews,
        hasStaleCustomCover: catalog.hasStaleCustomCover,
      );
    });

/// Temporary compatibility value used by the pre-carousel Tags strip.
class DirectoryPreviewResolutionList {
  const DirectoryPreviewResolutionList({
    required this.previews,
    this.hasStaleCustomCover = false,
  });

  final List<DirectoryPreview> previews;
  final bool hasStaleCustomCover;
}

Future<T> _withPreviewBookmarkScope<T>({
  required Ref ref,
  required String directoryPath,
  required String? bookmarkData,
  required _PreviewBuildToken buildToken,
  required T cancellationValue,
  required Future<T> Function(String scanTarget) resolve,
}) async {
  final bookmarkAccess = ref.read(directoryPreviewBookmarkAccessProvider);
  var startedAccess = false;
  var scanTarget = directoryPath;

  if (bookmarkData != null && bookmarkData.isNotEmpty) {
    try {
      final scopePath = await bookmarkAccess.startAccessingBookmark(
        bookmarkData,
      );
      startedAccess = true;
      scanTarget = resolveScanTarget(directoryPath, scopePath);
    } catch (_) {
      // Some scopes remain readable without a fresh start. Continue with the
      // stored path, but never report a stale custom cover on an eventual scan
      // failure.
    }
  }

  try {
    if (buildToken.isCancelled) {
      return cancellationValue;
    }
    return await resolve(scanTarget);
  } finally {
    if (startedAccess) {
      try {
        await bookmarkAccess.stopAccessingBookmark(bookmarkData!);
      } catch (_) {
        // A failed cleanup must not discard a successfully resolved catalog.
      }
    }
  }
}

Future<DirectoryPreviewCatalog> _buildCatalog(
  Ref ref,
  DirectoryPreviewCatalogQuery query, {
  required DirectoryCoverEntity? customCover,
  required _PreviewBuildToken buildToken,
}) async {
  const emptyCatalog = DirectoryPreviewCatalog(previews: <DirectoryPreview>[]);
  if (buildToken.isCancelled) {
    return emptyCatalog;
  }
  final diskCacheEnabled = ref.watch(thumbnailDiskCacheEnabledProvider);
  final thumbnailDiskCache = diskCacheEnabled
      ? ref.watch(thumbnailDiskCacheProvider)
      : null;
  final effectiveBookmarkData =
      query.bookmarkData ??
      await ref.watch(
        directoryPreviewInheritedBookmarkProvider(query.directoryPath).future,
      );
  if (buildToken.isCancelled) {
    return emptyCatalog;
  }

  final fileService = ref.watch(fileServiceProvider);
  return _withPreviewBookmarkScope(
    ref: ref,
    directoryPath: query.directoryPath,
    bookmarkData: effectiveBookmarkData,
    buildToken: buildToken,
    cancellationValue: emptyCatalog,
    resolve: (scanTarget) async {
      final customNames = <String>{
        if (customCover?.mode == DirectoryCoverMode.media)
          for (final selection in customCover!.selections)
            p.basename(selection.sourceFileName).toLowerCase(),
      };
      final candidates = await _scanPreviewCandidates(
        fileService,
        scanTarget,
        customNames,
      );
      if (buildToken.isCancelled) {
        // Disposed mid-build: discard without further filesystem work.
        return emptyCatalog;
      }
      if (candidates == null) {
        // A scan failure never proves a custom cover stale. Returning an
        // empty catalog makes a broken folder isolated from its neighbours.
        return emptyCatalog;
      }

      final previews = <DirectoryPreview>[];
      final customSourcePaths = <String>{};
      final missingCustomCoverFileNames = <String>[];

      if (customCover?.mode == DirectoryCoverMode.media) {
        for (final selection in customCover!.selections) {
          if (buildToken.isCancelled) {
            return emptyCatalog;
          }
          final customFile = candidates
              .customFiles[p.basename(selection.sourceFileName).toLowerCase()];
          if (customFile == null) {
            // Missing entries are only reported after a successful scan.
            // Inaccessible directories therefore retain every persisted
            // selection.
            missingCustomCoverFileNames.add(selection.sourceFileName);
            continue;
          }
          customSourcePaths.add(_normalizedSourcePath(customFile.path));
          final customPreview = await _createCustomPreview(
            file: customFile,
            fileService: fileService,
            mediaType: selection.mediaType,
            directoryPath: query.directoryPath,
            bookmarkData: effectiveBookmarkData,
          );
          if (buildToken.isCancelled) {
            return emptyCatalog;
          }
          if (customPreview != null) {
            previews.add(customPreview);
          }
        }
      }

      final hasStaleCustomCover = missingCustomCoverFileNames.isNotEmpty;
      for (final file in candidates.images) {
        if (previews.length >= _directoryPreviewLimit) {
          break;
        }
        if (customSourcePaths.contains(_normalizedSourcePath(file.path))) {
          continue;
        }
        previews.add(
          DirectoryImagePreview(
            sourcePath: file.path,
            bookmarkData: effectiveBookmarkData,
            hasStaleCustomCover: hasStaleCustomCover,
          ),
        );
      }

      if (thumbnailDiskCache != null &&
          previews.length < _directoryPreviewLimit) {
        var probedVideos = 0;
        for (final file in candidates.videos) {
          if (buildToken.isCancelled) {
            return emptyCatalog;
          }
          if (previews.length >= _directoryPreviewLimit ||
              probedVideos >= _videoProbeLimit) {
            break;
          }
          if (customSourcePaths.contains(_normalizedSourcePath(file.path))) {
            continue;
          }
          probedVideos += 1;
          final thumbnailPath = await _findCachedVideoThumbnail(
            file,
            thumbnailDiskCache,
            fileService: fileService,
            bookmarkData: effectiveBookmarkData,
          );
          if (buildToken.isCancelled) {
            return emptyCatalog;
          }
          if (thumbnailPath != null) {
            previews.add(
              DirectoryVideoPreview(
                sourcePath: file.path,
                thumbnailPath: thumbnailPath,
                bookmarkData: effectiveBookmarkData,
                hasStaleCustomCover: hasStaleCustomCover,
              ),
            );
          }
        }
      }

      return DirectoryPreviewCatalog(
        previews: List<DirectoryPreview>.unmodifiable(previews),
        missingCustomCoverFileNames: List<String>.unmodifiable(
          missingCustomCoverFileNames,
        ),
      );
    },
  );
}

/// Bounded, pre-sorted preview candidates from one directory scan.
///
/// Only the smallest images (up to the catalog limit plus any custom
/// selections that may displace them) and the smallest videos (up to the probe
/// limit plus custom selections) are retained, each in exact
/// [_compareFilesByName] order. This keeps the catalog's observable ordering
/// identical to a full sort while bounding work and memory for huge folders.
class _PreviewCandidates {
  const _PreviewCandidates({
    required this.customFiles,
    required this.images,
    required this.videos,
  });

  /// Custom-selection matches by lowercased basename; each value is the
  /// smallest-sorted direct child with that name.
  final Map<String, File> customFiles;

  /// Bounded smallest images in [_compareFilesByName] order.
  final List<File> images;

  /// Bounded smallest videos in [_compareFilesByName] order.
  final List<File> videos;
}

Future<_PreviewCandidates?> _scanPreviewCandidates(
  FileService fileService,
  String directoryPath,
  Set<String> customNames,
) async {
  late final List<FileSystemEntity> contents;
  try {
    contents = await fileService.getDirectoryContents(directoryPath);
  } catch (_) {
    return null;
  }
  final customFiles = <String, File>{};
  final images = <File>[];
  final videos = <File>[];
  // Custom selections can only displace automatic entries, so the bounds grow
  // with the (small) selection set while staying independent of the folder.
  final imageBound = _directoryPreviewLimit + customNames.length;
  final videoBound = _videoProbeLimit + customNames.length;
  for (final entity in contents) {
    if (entity is! File) {
      continue;
    }
    final baseName = p.basename(entity.path);
    if (isExcludedMediaFileName(baseName)) {
      continue;
    }
    final lowerName = baseName.toLowerCase();
    if (customNames.contains(lowerName)) {
      final existing = customFiles[lowerName];
      if (existing == null || _compareFilesByName(entity, existing) < 0) {
        customFiles[lowerName] = entity;
      }
    }
    switch (_mediaTypeForPath(fileService, entity.path)) {
      case MediaType.image:
        _insertBoundedCandidate(images, entity, imageBound);
      case MediaType.video:
        _insertBoundedCandidate(videos, entity, videoBound);
      case _:
        continue;
    }
  }
  return _PreviewCandidates(
    customFiles: customFiles,
    images: images,
    videos: videos,
  );
}

/// Inserts [file] into [sorted] keeping [_compareFilesByName] order.
///
/// The list never grows beyond [limit]; larger trailing entries are dropped,
/// so the retained prefix always equals the first entries of a full sort.
void _insertBoundedCandidate(List<File> sorted, File file, int limit) {
  var low = 0;
  var high = sorted.length;
  while (low < high) {
    final mid = (low + high) >> 1;
    if (_compareFilesByName(sorted[mid], file) <= 0) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  if (low >= limit && sorted.length >= limit) {
    return;
  }
  sorted.insert(low, file);
  if (sorted.length > limit) {
    sorted.removeLast();
  }
}

int _compareFilesByName(File first, File second) {
  final firstName = p.basename(first.path);
  final secondName = p.basename(second.path);
  final insensitive = firstName.toLowerCase().compareTo(
    secondName.toLowerCase(),
  );
  return insensitive == 0 ? firstName.compareTo(secondName) : insensitive;
}

String _normalizedSourcePath(String sourcePath) {
  return p.normalize(sourcePath).toLowerCase();
}

MediaType? _mediaTypeForPath(FileService fileService, String path) {
  return switch (fileService.getMediaTypeFromExtension(path)) {
    'image' => MediaType.image,
    'video' => MediaType.video,
    _ => null,
  };
}

Future<DirectoryCustomPreview?> _createCustomPreview({
  required File file,
  required FileService fileService,
  required MediaType mediaType,
  required String directoryPath,
  required String? bookmarkData,
}) async {
  try {
    final stat = await fileService.getFileStat(file.path);
    if (stat.type != FileSystemEntityType.file) {
      return null;
    }
    final name = p.basename(file.path);
    return DirectoryCustomPreview(
      media: MediaEntity(
        id: generateMediaIdFromMetadata(
          size: stat.size,
          lastModified: stat.modified,
          fileName: name,
        ),
        path: file.path,
        name: name,
        type: mediaType,
        size: stat.size,
        lastModified: stat.modified,
        tagIds: const <String>[],
        directoryId: generateDirectoryId(directoryPath),
        bookmarkData: bookmarkData,
      ),
      bookmarkData: bookmarkData,
    );
  } catch (_) {
    // A corrupt or disappearing custom file must not fail the entire catalog.
    // Its presence still prevents a stale-cover cleanup; a later successful
    // scan can decide whether it has actually gone away.
    return null;
  }
}

Future<String?> _findCachedVideoThumbnail(
  File video,
  ThumbnailDiskCache thumbnailDiskCache, {
  required FileService fileService,
  required String? bookmarkData,
}) async {
  try {
    final stat = await fileService.getFileStat(video.path);
    if (stat.type != FileSystemEntityType.file) {
      return null;
    }
    final request = ThumbnailRequest(
      path: video.path,
      mediaType: MediaType.video,
      sourceSize: stat.size,
      sourceLastModified: stat.modified,
      thumbnailSize: ThumbnailSize.medium,
      diskCacheEnabled: true,
      bookmarkData: bookmarkData,
    );
    return (await thumbnailDiskCache.read(request))?.path;
  } catch (_) {
    // A cache problem or one unreadable video should not suppress subsequent
    // entries in the same directory.
    return null;
  }
}
