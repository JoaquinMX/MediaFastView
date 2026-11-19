import '../../../media_library/domain/entities/directory_entity.dart';
import '../../../media_library/domain/entities/media_entity.dart';
import '../../../media_library/domain/repositories/directory_repository.dart';
import '../../../media_library/domain/repositories/media_repository.dart';
import '../entities/tag_entity.dart';
import '../entities/tag_usage.dart';
import '../repositories/tag_repository.dart';

/// Counts how many files and folders carry each tag.
///
/// Tallies every tag in **one pass** over the library rather than querying per
/// tag: `filterMediaByTags([tagId])` in a loop would be N round trips for N
/// tags, and the caller (the Manage Tags list) always wants all of them at once.
class GetTagUsageUseCase {
  const GetTagUsageUseCase({
    required TagRepository tagRepository,
    required MediaRepository mediaRepository,
    required DirectoryRepository directoryRepository,
  })  : _tagRepository = tagRepository,
        _mediaRepository = mediaRepository,
        _directoryRepository = directoryRepository;

  final TagRepository _tagRepository;
  final MediaRepository _mediaRepository;
  final DirectoryRepository _directoryRepository;

  /// Usage for every known tag, keyed by tag id.
  ///
  /// Tags nothing references come back as [TagUsage.none] rather than missing,
  /// so the UI can say "Unused" instead of showing nothing.
  Future<Map<String, TagUsage>> call() async {
    // One concurrent group: all three independent reads start together.
    final results = await Future.wait([
      _tagRepository.getTags(),
      _mediaRepository.getAllMedia(),
      _directoryRepository.getDirectories(),
    ]);
    final List<TagEntity> tags = results[0] as List<TagEntity>;
    final List<MediaEntity> media = results[1] as List<MediaEntity>;
    final List<DirectoryEntity> directories =
        results[2] as List<DirectoryEntity>;

    // Only tags that still exist get a row. An id left on an item by a tag
    // that has since been deleted would otherwise invent a row nothing can
    // act on.
    final knownIds = <String>{for (final tag in tags) tag.id};

    // Plain int counters, materialized into TagUsage once per tag at the end.
    // The previous shape copyWith-ed a TagUsage per assignment — one alloc
    // per tag reference on every item — to reach the same totals.
    final mediaCounts = <String, int>{};
    final directoryCounts = <String, int>{};

    for (final item in media) {
      for (final tagId in item.tagIds) {
        if (knownIds.contains(tagId)) {
          mediaCounts[tagId] = (mediaCounts[tagId] ?? 0) + 1;
        }
      }
    }
    for (final directory in directories) {
      for (final tagId in directory.tagIds) {
        if (knownIds.contains(tagId)) {
          directoryCounts[tagId] = (directoryCounts[tagId] ?? 0) + 1;
        }
      }
    }

    return <String, TagUsage>{
      for (final tag in tags)
        tag.id: TagUsage(
          mediaCount: mediaCounts[tag.id] ?? 0,
          directoryCount: directoryCounts[tag.id] ?? 0,
        ),
    };
  }
}
