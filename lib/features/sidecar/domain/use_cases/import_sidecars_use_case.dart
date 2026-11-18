import 'package:path/path.dart' as p;

import '../../../../core/services/file_service.dart';
import '../../../../core/services/logging_service.dart';
import '../../../../shared/utils/directory_id_utils.dart';
import '../../../../shared/utils/media_id_utils.dart';
import '../../../favorites/domain/entities/favorite_entity.dart';
import '../../../favorites/domain/entities/favorite_item_type.dart';
import '../../../favorites/domain/repositories/favorites_repository.dart';
import '../../../media_library/domain/entities/directory_entity.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_library/domain/repositories/directory_repository.dart';
import '../../../media_library/domain/repositories/media_repository.dart';
import '../../../tagging/domain/entities/tag_entity.dart';
import '../../../tagging/domain/repositories/tag_repository.dart';
import '../../../tagging/domain/use_cases/assign_tag_use_case.dart';
import '../../../tagging/domain/use_cases/create_tag_use_case.dart';
import '../entities/sidecar_backup.dart';
import '../entities/sidecar_folder_data.dart';
import '../entities/sidecar_import_preparation.dart';
import '../entities/sidecar_result.dart';
import '../repositories/sidecar_repository.dart';

/// Resolves a file path to the media type the app would assign it, or null when
/// the extension is unsupported. Injectable for testing.
typedef MediaTypeResolver = MediaType? Function(String path);

/// Shared stateless [FileService] for the default media-type resolver.
///
/// [FileService] carries no per-call state; constructing one per file only
/// adds allocation pressure on large imports.
final FileService _sharedFileService = FileService();

/// Restores a portable sidecar backup into the active profile.
///
/// Import remains additive: tags are matched by name, assignments are unioned,
/// and favorites are restored without deleting existing profile data.
class ImportSidecarsUseCase {
  ImportSidecarsUseCase({
    required this.directoryRepository,
    required this.mediaRepository,
    required this.favoritesRepository,
    required this.tagRepository,
    required this.createTagUseCase,
    required this.assignTagUseCase,
    required this.sidecarRepository,
    MediaTypeResolver? mediaTypeResolver,
  }) : mediaTypeResolver = mediaTypeResolver ?? _defaultMediaTypeResolver;

  final DirectoryRepository directoryRepository;
  final MediaRepository mediaRepository;
  final FavoritesRepository favoritesRepository;
  final TagRepository tagRepository;
  final CreateTagUseCase createTagUseCase;
  final AssignTagUseCase assignTagUseCase;
  final SidecarRepository sidecarRepository;
  final MediaTypeResolver mediaTypeResolver;

  static const int _defaultTagColor = 0xFF9E9E9E;

  /// Matches unchanged saved roots and identifies roots requiring user mapping.
  Future<SidecarImportPreparation> prepare(SidecarBackup backup) async {
    final currentRoots = await directoryRepository.getDirectories();
    final automaticMappings = <String, String>{};
    final unmatchedRoots = <SidecarBackupRoot>[];
    final usedCurrentRootIds = <String>{};

    // Invocation-local index: group current roots by their normalized path so
    // each saved root resolves with a single lookup instead of scanning every
    // current root. The key uses p.normalize, the exact comparator p.equals
    // uses on POSIX (normalize-equality), and each bucket keeps original
    // candidate order so first-unused-ID matching is preserved.
    // Note: sidecar backup/import runs on Apple platforms only
    // (FilePickerSidecarBackupFileService throws off macOS/iOS), so POSIX
    // case-sensitive equivalence is the correct semantics here.
    final currentRootsByPath = <String, List<DirectoryEntity>>{};
    for (final currentRoot in currentRoots) {
      final key = p.normalize(currentRoot.path);
      (currentRootsByPath[key] ??= <DirectoryEntity>[]).add(currentRoot);
    }

    for (final savedRoot in backup.roots) {
      DirectoryEntity? match;
      final candidates =
          currentRootsByPath[p.normalize(savedRoot.originalPath)];
      if (candidates != null) {
        for (final candidate in candidates) {
          if (!usedCurrentRootIds.contains(candidate.id)) {
            match = candidate;
            break;
          }
        }
      }
      if (match == null) {
        unmatchedRoots.add(savedRoot);
      } else {
        automaticMappings[savedRoot.originalPath] = match.id;
        usedCurrentRootIds.add(match.id);
      }
    }

    return SidecarImportPreparation(
      backup: backup,
      currentRoots: currentRoots,
      automaticRootMappings: automaticMappings,
      unmatchedRoots: unmatchedRoots,
    );
  }

  Future<SidecarImportResult> call({
    required SidecarBackup backup,
    required Map<String, String?> rootMappings,
    void Function(int done, int total)? onProgress,
  }) async {
    final directories = await directoryRepository.getDirectories();
    final currentRootsById = <String, DirectoryEntity>{
      for (final directory in directories) directory.id: directory,
    };
    _validateMappings(backup, rootMappings, currentRootsById);

    final folderDataByPath = <String, SidecarFolderData>{};
    final failures = <String>[];
    final total = backup.manifestCount;
    var processed = 0;
    var rootsSkipped = 0;

    void advanceProgress([int amount = 1]) {
      processed += amount;
      onProgress?.call(processed, total);
    }

    for (final savedRoot in backup.roots) {
      final currentRootId = rootMappings[savedRoot.originalPath];
      if (currentRootId == null) {
        rootsSkipped++;
        advanceProgress(savedRoot.manifestsByRelativeFolder.length);
        continue;
      }

      final currentRoot = currentRootsById[currentRootId];
      if (currentRoot == null) {
        failures.add(savedRoot.originalPath);
        advanceProgress(savedRoot.manifestsByRelativeFolder.length);
        continue;
      }

      var rootProcessed = 0;
      try {
        final report = await sidecarRepository.resolveBackupRoot(
          savedRoot,
          currentRoot,
          onFolderProcessed: () {
            rootProcessed++;
            advanceProgress();
          },
        );
        failures.addAll(report.failures);
        for (final data in report.folders) {
          folderDataByPath.putIfAbsent(
            p.normalize(data.folderPath),
            () => data,
          );
        }
      } catch (error) {
        LoggingService.instance.warning(
          '[Sidecar] Failed to access mapped root "${currentRoot.path}": $error',
        );
        failures.add(currentRoot.path);
        advanceProgress(
          savedRoot.manifestsByRelativeFolder.length - rootProcessed,
        );
      }
    }

    if (folderDataByPath.isEmpty) {
      return SidecarImportResult(
        rootsSkipped: rootsSkipped,
        failures: failures,
      );
    }

    // Snapshot the tag vocabulary and the media cache together: both futures
    // start before either is awaited, so the two serial waits become one
    // concurrent phase. eagerError is false so both reads run to completion;
    // the catch below then rethrows the tags error first, preserving the old
    // serial priority (tags before media) when both snapshots fail together.
    // Without this, a media failure completing while getTags is still pending
    // (or a tags failure thrown first) would leave mediaFuture without an
    // error listener and surface as an unhandled async error.
    final tagsFuture = tagRepository.getTags();
    final mediaFuture = mediaRepository.getAllMedia();
    List<dynamic> snapshots;
    try {
      snapshots = await Future.wait<dynamic>(<Future<dynamic>>[
        tagsFuture,
        mediaFuture,
      ], eagerError: false);
    } catch (_) {
      // Preserve serial error priority: a tags failure surfaces first even
      // when media also failed.
      await tagsFuture.then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) =>
            Error.throwWithStackTrace(error, stack),
      );
      rethrow;
    }
    final existingTags = snapshots[0] as List<TagEntity>;
    final allMedia = snapshots[1] as List<MediaEntity>;
    // Per-invocation canonical cache: each distinct raw reference is
    // trimmed/lower-cased once; later aliases hit the cached key instead of
    // paying trim().toLowerCase() again.
    final canonicalByRaw = <String, String>{};
    String canonicalKey(String name) {
      final cached = canonicalByRaw[name];
      if (cached != null) {
        return cached;
      }
      final key = name.trim().toLowerCase();
      canonicalByRaw[name] = key;
      return key;
    }

    // Successful tag ids resolve with a synchronous map lookup. Only misses
    // await createTagUseCase; failures are never cached so a later reference
    // to the same name retries creation.
    final tagIdByKey = <String, String>{
      for (final tag in existingTags) tag.name.trim().toLowerCase(): tag.id,
    };

    final existingMediaById = <String, MediaEntity>{
      for (final media in allMedia) media.id: media,
    };
    final rootByFolder = <String, DirectoryEntity>{
      for (final directory in directories)
        p.normalize(directory.path): directory,
    };

    final now = DateTime.now();
    var tagsCreated = 0;
    // Monotonic per-reference loss count: a creation failure marks one
    // (file/folder, tag) assignment lost. Later retries that succeed do NOT
    // decrement — the earlier upsert already went out untagged and is never
    // revisited — so the result stays honest about partial imports.
    var tagsSkipped = 0;
    // Same-run duplicate media ids: the id derives from file metadata, so
    // two folders can carry the same file. Both link, but only the last
    // entry's tags survive the upsert; count the collisions so the
    // overwrite is visible instead of silent.
    var duplicateMediaIds = 0;
    final seenMediaIds = <String>{};
    var filesLinked = 0;
    var filesNotFound = 0;
    var favoritesApplied = 0;
    final mediaToUpsert = <MediaEntity>[];
    final favoritesToAdd = <FavoriteEntity>[];
    final directoryTagAssignments = <String, List<String>>{};
    // Directory ids are content hashes; compute each needed folder's once and
    // reuse it for every new file inside instead of hashing per file.
    final directoryIdCache = <String, String>{};

    String directoryIdForFolder(String folderPath) {
      return directoryIdCache.putIfAbsent(
        folderPath,
        () => generateDirectoryId(folderPath),
      );
    }

    Future<String?> resolveTagId(String name, int color) async {
      final key = canonicalKey(name);
      if (key.isEmpty) {
        return null;
      }
      final hit = tagIdByKey[key];
      if (hit != null) {
        return hit;
      }
      try {
        final created = await createTagUseCase.createTag(
          name: name.trim(),
          color: color,
        );
        tagIdByKey[key] = created.id;
        tagsCreated++;
        return created.id;
      } catch (error) {
        LoggingService.instance.warning(
          '[Sidecar] Skipping tag "${sanitizeForLog(name)}": $error',
        );
        tagsSkipped++;
        return null;
      }
    }

    for (final folderEntry in folderDataByPath.entries) {
      final data = folderEntry.value;
      final manifest = data.manifest;
      filesNotFound += data.missingFileNames.length;

      for (final entry in manifest.files.entries) {
        final fileName = entry.key;
        final fileEntry = entry.value;
        final stat = data.liveStats[fileName];
        if (stat == null) {
          continue;
        }

        final filePath = p.join(data.folderPath, fileName);
        final mediaType = mediaTypeResolver(filePath);
        if (mediaType == null) {
          continue;
        }

        final lastModified = DateTime.fromMillisecondsSinceEpoch(stat.mtimeMs);
        final mediaId = generateMediaIdFromMetadata(
          size: stat.size,
          lastModified: lastModified,
          fileName: fileName,
        );

        final existing = existingMediaById[mediaId];
        final tagIds = <String>{...?existing?.tagIds};
        for (final tagName in fileEntry.tags) {
          final color = manifest.tags[tagName]?.color ?? _defaultTagColor;
          final id = await resolveTagId(tagName, color);
          if (id != null) {
            tagIds.add(id);
          }
        }

        mediaToUpsert.add(
          MediaEntity(
            id: mediaId,
            path: filePath,
            name: fileName,
            type: mediaType,
            size: stat.size,
            lastModified: lastModified,
            tagIds: tagIds.toList(),
            directoryId:
                existing?.directoryId ?? directoryIdForFolder(data.folderPath),
            bookmarkData: existing?.bookmarkData,
          ),
        );
        // Same-run repeats share the metadata-derived id: each repeat
        // overwrites the previous pending upsert, so only the last
        // entry's tags survive. Linked either way; counted for honesty.
        if (!seenMediaIds.add(mediaId)) {
          duplicateMediaIds++;
        }
        filesLinked++;

        if (fileEntry.favorite) {
          favoritesToAdd.add(
            FavoriteEntity(
              itemId: mediaId,
              itemType: FavoriteItemType.media,
              addedAt: now,
            ),
          );
        }
      }

      // The entry key is already the normalized folder path (putIfAbsent above),
      // so reuse it instead of normalizing the raw path a second time.
      final root = rootByFolder[folderEntry.key];
      if (root != null &&
          (manifest.folderTags.isNotEmpty || manifest.folderFavorite)) {
        if (manifest.folderTags.isNotEmpty) {
          final tagIds = <String>{...root.tagIds};
          for (final tagName in manifest.folderTags) {
            final color = manifest.tags[tagName]?.color ?? _defaultTagColor;
            final id = await resolveTagId(tagName, color);
            if (id != null) {
              tagIds.add(id);
            }
          }
          directoryTagAssignments[root.id] = tagIds.toList();
        }
        if (manifest.folderFavorite) {
          favoritesToAdd.add(
            FavoriteEntity(
              itemId: root.id,
              itemType: FavoriteItemType.directory,
              addedAt: now,
            ),
          );
        }
      }
    }

    if (mediaToUpsert.isNotEmpty) {
      await mediaRepository.upsertMedia(mediaToUpsert);
    }
    if (directoryTagAssignments.isNotEmpty) {
      // One heterogeneous batch: each directory keeps its own additive,
      // deduplicated tag list. The Isar implementation merges rather than
      // replaces, so other profiles' ids survive, and reports missing rows
      // instead of throwing for them. Values already originate from ordered
      // sets, so no additional dedup copy is needed.
      final payload = <String, List<String>>{
        for (final entry in directoryTagAssignments.entries)
          entry.key: List<String>.unmodifiable(entry.value),
      };
      final batchResult = await directoryRepository.updateDirectoryTagsBatch(
        payload,
      );
      if (batchResult.hasFailures) {
        final remaining = <String, String>{};
        for (final failure in batchResult.failureReasons.entries) {
          if (_isMissingDirectoryReason(failure.value)) {
            // A directory that disappeared after the snapshot stays skipped,
            // exactly as the old per-directory get-then-set did.
            continue;
          }
          remaining[failure.key] = failure.value;
        }
        if (remaining.isNotEmpty) {
          // Any other failure must neither read as success nor allow the
          // favorites below to be written after a partial tag update.
          // Batch keys are directory ids while every other failures entry
          // is an absolute folder/root path, so map ids back to their
          // display paths. Fall back to the raw id only if it no longer
          // resolves to a tracked root (removed concurrently), since an
          // opaque id is still better than dropping the failure.
          // Log each non-missing reason before returning: failures stays
          // path-typed, so without this the reason text would be lost.
          for (final entry in remaining.entries) {
            final path = currentRootsById[entry.key]?.path ?? entry.key;
            LoggingService.instance.warning(
              '[Sidecar] Failed to update tags for directory "$path" (${entry.key}): ${entry.value}',
            );
            failures.add(path);
          }
          return SidecarImportResult(
            manifestsRead: folderDataByPath.length,
            filesLinked: filesLinked,
            tagsCreated: tagsCreated,
            favoritesApplied: 0,
            tagsSkipped: tagsSkipped,
            duplicateMediaIds: duplicateMediaIds,
            filesNotFound: filesNotFound,
            rootsSkipped: rootsSkipped,
            failures: failures,
          );
        }
      }
    }
    if (favoritesToAdd.isNotEmpty) {
      await favoritesRepository.addFavorites(favoritesToAdd);
      favoritesApplied = favoritesToAdd.length;
    }

    return SidecarImportResult(
      manifestsRead: folderDataByPath.length,
      filesLinked: filesLinked,
      tagsCreated: tagsCreated,
      favoritesApplied: favoritesApplied,
      tagsSkipped: tagsSkipped,
      duplicateMediaIds: duplicateMediaIds,
      filesNotFound: filesNotFound,
      rootsSkipped: rootsSkipped,
      failures: failures,
    );
  }

  void _validateMappings(
    SidecarBackup backup,
    Map<String, String?> rootMappings,
    Map<String, DirectoryEntity> currentRootsById,
  ) {
    final usedCurrentRootIds = <String>{};
    for (final savedRoot in backup.roots) {
      if (!rootMappings.containsKey(savedRoot.originalPath)) {
        throw ArgumentError(
          'Missing mapping for saved root ${savedRoot.originalPath}.',
        );
      }
      final currentRootId = rootMappings[savedRoot.originalPath];
      if (currentRootId == null) {
        continue;
      }
      if (!currentRootsById.containsKey(currentRootId)) {
        throw ArgumentError('Mapped library root is no longer available.');
      }
      if (!usedCurrentRootIds.add(currentRootId)) {
        throw ArgumentError(
          'Each current library root can be mapped only once.',
        );
      }
    }
  }
}

bool _isMissingDirectoryReason(String reason) {
  return reason == 'Directory not found';
}

MediaType? _defaultMediaTypeResolver(String path) {
  switch (_sharedFileService.getMediaTypeFromExtension(path)) {
    case 'image':
      return MediaType.image;
    case 'video':
      return MediaType.video;
    case 'audio':
      return MediaType.audio;
    case 'text':
      return MediaType.text;
    default:
      return null;
  }
}
