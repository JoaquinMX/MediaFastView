import '../../../../core/utils/batch_update_result.dart';
import '../../../media_library/domain/entities/directory_entity.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_library/domain/repositories/directory_repository.dart';
import '../../../media_library/domain/repositories/media_repository.dart';

/// Thrown when clearing tag assignments leaves failed rows behind.
///
/// Carries the per-item failure reasons for both batches so callers can
/// surface an actionable message. The message names every failed ID.
class ClearTagAssignmentsException implements Exception {
  const ClearTagAssignmentsException({
    this.directoryFailures = const <String, String>{},
    this.mediaFailures = const <String, String>{},
  });

  final Map<String, String> directoryFailures;
  final Map<String, String> mediaFailures;

  /// Every failed item ID across both batches.
  List<String> get failedIds => <String>[
        ...directoryFailures.keys,
        ...mediaFailures.keys,
      ];

  @override
  String toString() {
    final details = <String>[
      for (final entry in directoryFailures.entries)
        'directory ${entry.key}: ${entry.value}',
      for (final entry in mediaFailures.entries)
        'media ${entry.key}: ${entry.value}',
    ].join('; ');
    return 'ClearTagAssignmentsException: failed to clear tag assignments '
        'for ${failedIds.join(', ')} ($details)';
  }
}

/// Use case for removing tag assignments from all directories and media items.
class ClearTagAssignmentsUseCase {
  const ClearTagAssignmentsUseCase({
    required this.directoryRepository,
    required this.mediaRepository,
  });

  final DirectoryRepository directoryRepository;
  final MediaRepository mediaRepository;

  /// Clears all tag assignments while leaving tag definitions intact.
  ///
  /// Attempts both the directory batch and the media batch (subject to the
  /// empty-payload zero-call gates): when the earlier batch returns per-item
  /// failures instead of throwing, the later batch still runs and every
  /// failure is reported together. A batch that throws aborts the sequence
  /// before the later batch runs. When either batch reports failures,
  /// throws [ClearTagAssignmentsException] carrying the failed IDs and
  /// reasons, so callers such as [ClearTagsUseCase] abort before deleting
  /// tag definitions that failed rows still reference.
  Future<void> call() async {
    // Both discovery reads are independent, so they run in one concurrent
    // group. The mutation batches below stay serial: Isar admits a single
    // writer, and the empty-payload zero-call gates are per repository.
    final discovered = await Future.wait([
      directoryRepository.getDirectories(),
      mediaRepository.getAllMedia(),
    ]);
    final directories = discovered[0] as List<DirectoryEntity>;
    final mediaItems = discovered[1] as List<MediaEntity>;

    final directoryPayload = <String, List<String>>{};
    for (final directory in directories) {
      if (directory.tagIds.isNotEmpty) {
        directoryPayload[directory.id] = const <String>[];
      }
    }
    BatchUpdateResult? directoryResult;
    if (directoryPayload.isNotEmpty) {
      directoryResult =
          await directoryRepository.updateDirectoryTagsBatch(directoryPayload);
    }

    BatchUpdateResult? mediaResult;
    if (mediaItems.isNotEmpty) {
      final mediaPayload = <String, List<String>>{};
      for (final media in mediaItems) {
        if (media.tagIds.isNotEmpty) {
          mediaPayload[media.id] = const <String>[];
        }
      }

      if (mediaPayload.isNotEmpty) {
        mediaResult =
            await mediaRepository.updateMediaTagsBatch(mediaPayload);
      }
    }

    final directoryFailures =
        directoryResult?.failureReasons ?? const <String, String>{};
    final mediaFailures =
        mediaResult?.failureReasons ?? const <String, String>{};
    if (directoryFailures.isNotEmpty || mediaFailures.isNotEmpty) {
      throw ClearTagAssignmentsException(
        directoryFailures: Map<String, String>.unmodifiable(directoryFailures),
        mediaFailures: Map<String, String>.unmodifiable(mediaFailures),
      );
    }
  }
}
