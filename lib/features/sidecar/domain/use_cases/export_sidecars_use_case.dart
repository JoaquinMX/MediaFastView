import 'package:path/path.dart' as p;

import '../../../../core/services/logging_service.dart';
import '../../../favorites/domain/entities/favorite_entity.dart';
import '../../../favorites/domain/entities/favorite_item_type.dart';
import '../../../favorites/domain/repositories/favorites_repository.dart';
import '../../../media_library/domain/entities/directory_entity.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_library/domain/repositories/directory_repository.dart';
import '../../../media_library/domain/repositories/media_repository.dart';
import '../../../tagging/domain/entities/tag_entity.dart';
import '../../../tagging/domain/repositories/tag_repository.dart';
import '../entities/sidecar_backup.dart';
import '../entities/sidecar_file_entry.dart';
import '../entities/sidecar_manifest.dart';
import '../entities/sidecar_result.dart';

/// Builds a portable backup of the active profile's tags and favorites.
///
/// The existing per-folder manifest shape remains embedded in the backup, while
/// library roots and root-relative folder paths make it possible to restore
/// from a separately selected file.
///
/// Read plan: [DirectoryRepository.getDirectories] runs first (it performs
/// migration) and gates everything else. The media, favorites, and tag reads
/// then overlap in a single concurrent phase, so the fetch latency is
/// `T(directories) + max(T(media), T(favorites), T(tags))` instead of the sum
/// of all four.
class ExportSidecarsUseCase {
  const ExportSidecarsUseCase({
    required this.mediaRepository,
    required this.directoryRepository,
    required this.favoritesRepository,
    required this.tagRepository,
  });

  final MediaRepository mediaRepository;
  final DirectoryRepository directoryRepository;
  final FavoritesRepository favoritesRepository;
  final TagRepository tagRepository;

  Future<SidecarExportPreparation> call({
    void Function(int done, int total)? onProgress,
  }) async {
    final directories = await directoryRepository.getDirectories();
    if (directories.isEmpty) {
      return SidecarExportPreparation(
        backup: SidecarBackup(generatedAt: DateTime.now()),
        result: const SidecarExportResult(),
      );
    }

    // One concurrent phase: all three snapshot reads overlap. eagerError is
    // false so every read runs to completion; the catch below then rethrows
    // the media error first, preserving the old serial priority (media before
    // favorites/tags) when several snapshots fail together.
    final mediaFuture = mediaRepository.getAllMedia();
    final favoritesFuture = favoritesRepository.getFavorites();
    final tagsFuture = tagRepository.getTags();
    List<dynamic> snapshots;
    try {
      snapshots = await Future.wait([
        mediaFuture,
        favoritesFuture,
        tagsFuture,
      ], eagerError: false);
    } catch (_) {
      // Preserve serial error priority: a media failure surfaces first even
      // when favorites/tags also failed.
      await mediaFuture.then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) =>
            Error.throwWithStackTrace(error, stack),
      );
      rethrow;
    }
    final allMedia = snapshots[0] as List<MediaEntity>;
    final favorites = snapshots[1] as List<FavoriteEntity>;
    final tags = snapshots[2] as List<TagEntity>;

    final tagsById = <String, TagEntity>{for (final tag in tags) tag.id: tag};
    final favoriteMediaIds = <String>{
      for (final favorite in favorites)
        if (favorite.itemType == FavoriteItemType.media) favorite.itemId,
    };
    final favoriteDirectoryIds = <String>{
      for (final favorite in favorites)
        if (favorite.itemType == FavoriteItemType.directory) favorite.itemId,
    };

    // Group only the K media that can contribute to a manifest (resolvable
    // tag or favorite) instead of all M non-directory media. The full folder
    // set is tracked separately so candidate folders and sorted progress
    // callbacks are unchanged: folders whose manifests end up empty still
    // advance progress.
    //
    // Grouping is memoized two ways without changing observable output:
    // normalized parents are cached by raw dirname (M media sharing folders
    // normalize once per distinct dirname), and each retained record resolves
    // its tags and favorite membership once here in a single pass over its
    // tag ids. The manifest loop below reuses that resolution instead of
    // scanning tag ids a second time.
    final folderByRawDirname = <String, String>{};
    final mediaByFolder = <String, List<_RetainedMedia>>{};
    final allMediaFolders = <String>{};
    for (final media in allMedia) {
      if (media.type == MediaType.directory) {
        continue;
      }
      final rawDirname = p.dirname(media.path);
      var folder = folderByRawDirname[rawDirname];
      if (folder == null) {
        folder = p.normalize(rawDirname);
        folderByRawDirname[rawDirname] = folder;
      }
      allMediaFolders.add(folder);
      List<TagEntity>? resolvedTags;
      for (final tagId in media.tagIds) {
        final tag = tagsById[tagId];
        if (tag != null) {
          (resolvedTags ??= <TagEntity>[]).add(tag);
        }
      }
      final isFavorite = favoriteMediaIds.contains(media.id);
      if ((resolvedTags == null || resolvedTags.isEmpty) && !isFavorite) {
        continue;
      }
      mediaByFolder.putIfAbsent(folder, () => <_RetainedMedia>[]).add(
        _RetainedMedia(
          media: media,
          resolvedTags: resolvedTags ?? const <TagEntity>[],
          isFavorite: isFavorite,
        ),
      );
    }

    final rootByFolder = <String, DirectoryEntity>{
      for (final directory in directories)
        p.normalize(directory.path): directory,
    };

    // Every folder that might carry a manifest: every folder seen on disk,
    // plus tracked roots that have folder tags or are favorited.
    final candidateFolders = <String>{...allMediaFolders};
    for (final directory in directories) {
      if (directory.tagIds.isNotEmpty ||
          favoriteDirectoryIds.contains(directory.id)) {
        candidateFolders.add(p.normalize(directory.path));
      }
    }

    // Longest-raw-path ownership, computed once: order roots by descending
    // raw path length with original-order ties, then the first covering root
    // wins per folder. This preserves the existing p.equals/p.isWithin
    // semantics and original stored root paths; worst case stays O(F*R), the
    // win is a demonstrated early-exit comparison reduction, not a new bound.
    final orderedRoots = _rootsByDescendingRawLength(directories);

    final generatedAt = DateTime.now();
    final manifestsByFolder = <String, SidecarManifest>{};
    // Final favorite totals per manifest folder (favorited files plus one
    // when the folder itself is favorited), recorded at build time so the
    // summary below never rescans accepted file entries.
    final favoritesByFolder = <String, int>{};
    final sortedCandidateFolders = candidateFolders.toList()..sort();
    var processed = 0;
    // Folders that lost at least one file entry to an unsafe file name. The
    // decoder rejects a whole backup when any embedded file name is unsafe,
    // so export skips those entries and reports their folder here instead of
    // producing an archive the importer would refuse in full.
    final unsafeNameFolders = <String>{};

    for (final folder in sortedCandidateFolders) {
      final vocab = <String, SidecarTagDef>{};
      final files = <String, SidecarFileEntry>{};
      // Collision-aware count of favorited entries in [files]: duplicate
      // basenames overwrite with later entries winning, so the count tracks
      // the current map (delta on replace) instead of incrementing per
      // media record. A naive per-media counter would drift whenever an
      // overwrite changes favorite status.
      var fileFavorites = 0;

      for (final retained in mediaByFolder[folder] ??
          const <_RetainedMedia>[]) {
        final media = retained.media;
        if (!SidecarBackupRoot.isSafeFileName(media.name)) {
          unsafeNameFolders.add(folder);
          continue;
        }
        final tagNames = <String>[];
        for (final tag in retained.resolvedTags) {
          tagNames.add(tag.name);
          vocab[tag.name] = SidecarTagDef(color: tag.color);
        }
        final isFavorite = retained.isFavorite;
        if (tagNames.isEmpty && !isFavorite) {
          continue;
        }
        final previous = files[media.name];
        if (previous != null) {
          if (previous.favorite && !isFavorite) {
            fileFavorites--;
          } else if (!previous.favorite && isFavorite) {
            fileFavorites++;
          }
        } else if (isFavorite) {
          fileFavorites++;
        }
        files[media.name] = SidecarFileEntry(
          size: media.size,
          mtimeMs: media.lastModified.millisecondsSinceEpoch,
          tags: tagNames,
          favorite: isFavorite,
        );
      }

      final root = rootByFolder[folder];
      final folderTagNames = <String>[];
      var folderFavorite = false;
      if (root != null) {
        for (final tagId in root.tagIds) {
          final tag = tagsById[tagId];
          if (tag == null) {
            continue;
          }
          folderTagNames.add(tag.name);
          vocab[tag.name] = SidecarTagDef(color: tag.color);
        }
        folderFavorite = favoriteDirectoryIds.contains(root.id);
      }

      final manifest = SidecarManifest(
        generatedAt: generatedAt,
        folderTags: folderTagNames,
        folderFavorite: folderFavorite,
        tags: vocab,
        files: files,
      );
      if (manifest.isEmpty) {
        processed++;
        onProgress?.call(processed, sortedCandidateFolders.length);
        continue;
      }
      manifestsByFolder[folder] = manifest;
      favoritesByFolder[folder] =
          fileFavorites + (folderFavorite ? 1 : 0);
      processed++;
      onProgress?.call(processed, sortedCandidateFolders.length);
    }

    // Assign each manifest folder to the deepest tracked root and store a
    // root-relative path. No media-root filesystem access is needed to create a
    // metadata-only backup, so stale cached entries remain recoverable.
    final manifestsByRootId = <String, Map<String, SidecarManifest>>{};
    // Favorite totals keyed exactly like [manifestsByRootId], so a duplicate
    // relative-folder key replacing its manifest also replaces its total and
    // the summary below only ever aggregates final accepted output.
    final favoritesByRootRelative = <String, Map<String, int>>{};
    final rootsById = <String, DirectoryEntity>{};
    final failures = <String>{};
    for (final entry in manifestsByFolder.entries) {
      final root = _deepestRootCoveringOrdered(entry.key, orderedRoots);
      if (root == null) {
        failures.add(entry.key);
        continue;
      }
      rootsById[root.id] = root;
      final relativeFolder = p.relative(entry.key, from: root.path);
      final portableRelativeFolder = relativeFolder == '.'
          ? '.'
          : relativeFolder.split(p.separator).join('/');
      manifestsByRootId.putIfAbsent(
        root.id,
        () => <String, SidecarManifest>{},
      )[portableRelativeFolder] = entry.value;
      // The lockstep side table is written together with the manifest map
      // above, but a missing total must never abort the whole export: count
      // zero and log loudly instead.
      final folderFavorites = favoritesByFolder[entry.key];
      if (folderFavorites == null) {
        LoggingService.instance.warning(
          '[Sidecar] Missing favorite total for folder "${entry.key}".',
        );
      }
      favoritesByRootRelative.putIfAbsent(
        root.id,
        () => <String, int>{},
      )[portableRelativeFolder] = folderFavorites ?? 0;
    }

    // Folders rejected for unsafe file names are reported even when their
    // manifest never reached the root-assignment loop (empty after skips).
    // failures is a LinkedHashSet, so insertion order (and the resulting
    // failures list order) matches the previous List-with-contains behavior:
    // unowned folders keep their assignment-loop positions first, then the
    // unsafe folders are appended late with exact deduplication (a folder
    // that is both keeps its earlier position). The explicit sort pins the
    // order to sorted-candidate order even though the unsafe set is already
    // inserted in that order today. This replaces rescanning every
    // candidate folder with a single pass over only the unsafe set.
    failures.addAll(unsafeNameFolders.toList()..sort());

    final backupRoots = <SidecarBackupRoot>[
      for (final entry in manifestsByRootId.entries)
        SidecarBackupRoot(
          originalPath: rootsById[entry.key]!.path,
          name: rootsById[entry.key]!.name,
          manifestsByRelativeFolder: entry.value,
        ),
    ];

    // Count only manifests that made it into a saved-root record, reading
    // the per-manifest favorite totals recorded at build time instead of
    // rescanning every accepted file entry. files.length is O(1) on the
    // final map, and the stored favorite totals already account for
    // basename/relative-key overwrites, so the summary cannot drift from
    // the shipped output.
    var manifestsSaved = 0;
    var filesCovered = 0;
    var favoritesCovered = 0;
    for (final entry in manifestsByRootId.entries) {
      final favoritesByRelative =
          favoritesByRootRelative[entry.key] ?? const <String, int>{};
      for (final relativeEntry in entry.value.entries) {
        manifestsSaved++;
        filesCovered += relativeEntry.value.files.length;
        final relativeFavorites = favoritesByRelative[relativeEntry.key];
        if (relativeFavorites == null) {
          LoggingService.instance.warning(
            '[Sidecar] Missing favorite total for "'
            '${entry.key}/${relativeEntry.key}".',
          );
        }
        favoritesCovered += relativeFavorites ?? 0;
      }
    }

    return SidecarExportPreparation(
      backup: SidecarBackup(generatedAt: generatedAt, roots: backupRoots),
      result: SidecarExportResult(
        rootsSaved: backupRoots.length,
        manifestsSaved: manifestsSaved,
        filesCovered: filesCovered,
        favoritesCovered: favoritesCovered,
        failures: failures.toList(),
      ),
    );
  }

  /// Roots ordered by descending raw path length, preserving original order
  /// on ties so the first covering root matches longest-raw-path ownership.
  List<DirectoryEntity> _rootsByDescendingRawLength(
    List<DirectoryEntity> directories,
  ) {
    final order = List<int>.generate(directories.length, (index) => index)
      ..sort((a, b) {
        final byLength = directories[b].path.length.compareTo(
          directories[a].path.length,
        );
        if (byLength != 0) {
          return byLength;
        }
        return a.compareTo(b);
      });
    return <DirectoryEntity>[for (final index in order) directories[index]];
  }

  /// The tracked root covering [folder]: the first root in longest-raw-path
  /// order that equals or contains the folder.
  DirectoryEntity? _deepestRootCoveringOrdered(
    String folder,
    List<DirectoryEntity> orderedRoots,
  ) {
    for (final directory in orderedRoots) {
      final covers =
          p.equals(directory.path, folder) ||
          p.isWithin(directory.path, folder);
      if (covers) {
        return directory;
      }
    }
    return null;
  }
}

/// A media record retained for manifest building with its tag and favorite
/// resolution computed once during grouping, so later stages never rescan
/// its tag ids.
class _RetainedMedia {
  const _RetainedMedia({
    required this.media,
    required this.resolvedTags,
    required this.isFavorite,
  });

  final MediaEntity media;

  /// Tags from [MediaEntity.tagIds] that resolved against the tag snapshot,
  /// in original tag-id order.
  final List<TagEntity> resolvedTags;

  final bool isFavorite;
}
