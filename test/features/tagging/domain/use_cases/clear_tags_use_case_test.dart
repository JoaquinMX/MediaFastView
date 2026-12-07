import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/tag_repository.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/clear_tag_assignments_use_case.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/clear_tags_use_case.dart';

class _FakeDirectories implements DirectoryRepository {
  _FakeDirectories(this.directories, this.log, [Map<String, String>? failures])
    : failures = failures ?? const <String, String>{};

  List<DirectoryEntity> directories;
  final List<String> log;
  final Map<String, String> failures;
  int batchCalls = 0;

  @override
  Future<List<DirectoryEntity>> getDirectories() async =>
      List<DirectoryEntity>.unmodifiable(directories);

  @override
  Future<BatchUpdateResult> updateDirectoryTagsBatch(
    Map<String, List<String>> directoryTags,
  ) async {
    batchCalls++;
    log.add('directories:${directoryTags.keys.join(',')}');
    final failureReasons = <String, String>{};
    final successfulIds = <String>[];
    for (final entry in directoryTags.entries) {
      final reason = failures[entry.key];
      if (reason != null) {
        failureReasons[entry.key] = reason;
        continue;
      }
      final index = directories.indexWhere((d) => d.id == entry.key);
      if (index >= 0) {
        directories[index] = directories[index].copyWith(
          tagIds: List<String>.from(entry.value),
        );
      }
      successfulIds.add(entry.key);
    }
    return BatchUpdateResult(
      successfulIds: successfulIds,
      failureReasons: failureReasons,
    );
  }

  @override
  Future<void> addDirectory(
    DirectoryEntity directory, {
    bool silent = false,
  }) async {
    directories.add(directory);
  }

  @override
  Future<void> clearAllDirectories() async => directories.clear();

  @override
  Future<List<DirectoryEntity>> filterDirectoriesByTags(List<String> tagIds) =>
      throw UnimplementedError();

  @override
  Future<DirectoryEntity?> getDirectoryById(String id) =>
      throw UnimplementedError();

  @override
  Future<void> refreshChangedLibraryRoots() => throw UnimplementedError();

  @override
  Future<void> removeDirectory(String id) => throw UnimplementedError();

  @override
  Future<List<DirectoryEntity>> searchDirectories(String query) =>
      throw UnimplementedError();

  @override
  Future<void> updateDirectoryBookmark(
    String directoryId,
    String? bookmarkData,
  ) => throw UnimplementedError();

  @override
  Future<void> updateDirectoryMetadata(
    String directoryId, {
    String? path,
    String? name,
    String? bookmarkData,
  }) => throw UnimplementedError();

  @override
  Future<void> updateDirectoryTags(String directoryId, List<String> tagIds) =>
      throw UnimplementedError();
}

class _FakeMedia implements MediaRepository {
  _FakeMedia(this.items, this.log, [Map<String, String>? failures])
    : failures = failures ?? const <String, String>{};

  List<MediaEntity> items;
  final List<String> log;
  final Map<String, String> failures;
  int batchCalls = 0;

  @override
  Future<List<MediaEntity>> getAllMedia() async =>
      List<MediaEntity>.unmodifiable(items);

  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) async {
    batchCalls++;
    log.add('media:${mediaTags.keys.join(',')}');
    final failureReasons = <String, String>{};
    final successfulIds = <String>[];
    for (final entry in mediaTags.entries) {
      final reason = failures[entry.key];
      if (reason != null) {
        failureReasons[entry.key] = reason;
        continue;
      }
      final index = items.indexWhere((m) => m.id == entry.key);
      if (index >= 0) {
        items[index] = items[index].copyWith(
          tagIds: List<String>.from(entry.value),
        );
      }
      successfulIds.add(entry.key);
    }
    return BatchUpdateResult(
      successfulIds: successfulIds,
      failureReasons: failureReasons,
    );
  }

  @override
  Future<void> clearAllMedia() async => items.clear();

  @override
  Future<List<MediaEntity>> filterMediaByTags(List<String> tagIds) =>
      throw UnimplementedError();

  @override
  Future<List<MediaEntity>> filterMediaByTagsForDirectory(
    List<String> tagIds,
    String directoryPath, {
    String? bookmarkData,
  }) => throw UnimplementedError();

  @override
  Future<Map<String, DirectoryMediaCounts>> getDirectoryMediaCounts() =>
      throw UnimplementedError();

  @override
  Future<MediaEntity?> getMediaById(String id) => throw UnimplementedError();

  @override
  Future<List<MediaEntity>> getMediaForDirectory(String directoryId) =>
      throw UnimplementedError();

  @override
  Future<List<MediaEntity>> getMediaForDirectoryPath(
    String directoryPath, {
    String? bookmarkData,
  }) => throw UnimplementedError();

  @override
  Future<int> pruneMissingMedia() => throw UnimplementedError();

  @override
  Future<void> removeMediaForDirectory(String directoryId) =>
      throw UnimplementedError();

  @override
  Future<void> removeMediaNotInDirectories(List<String> directoryIds) =>
      throw UnimplementedError();

  @override
  Future<int> rescanLibrary({void Function(int done, int total)? onProgress}) =>
      throw UnimplementedError();

  @override
  Future<void> updateMediaTags(String mediaId, List<String> tagIds) =>
      throw UnimplementedError();

  @override
  Future<void> upsertMedia(List<MediaEntity> media) =>
      throw UnimplementedError();
}

class _FakeTags implements TagRepository {
  _FakeTags(this.tags, this.log);

  List<TagEntity> tags;
  final List<String> log;

  @override
  Future<void> clearTags() async {
    log.add('clearTags');
    tags.clear();
  }

  @override
  Future<void> createTag(TagEntity tag) async => tags.add(tag);

  @override
  Future<void> deleteTag(String id) async =>
      tags.removeWhere((tag) => tag.id == id);

  @override
  Future<TagEntity?> getTagById(String id) async =>
      tags.where((tag) => tag.id == id).firstOrNull;

  @override
  Future<List<TagEntity>> getTags() async => List<TagEntity>.unmodifiable(tags);

  @override
  Future<void> updateTag(TagEntity tag) async {
    final index = tags.indexWhere((existing) => existing.id == tag.id);
    if (index >= 0) {
      tags[index] = tag;
    }
  }
}

DirectoryEntity directory(String id, List<String> tagIds) => DirectoryEntity(
  id: id,
  path: '/Photos/$id',
  name: id,
  thumbnailPath: null,
  tagIds: tagIds,
  lastModified: DateTime(2024),
);

MediaEntity media(String id, List<String> tagIds) => MediaEntity(
  id: id,
  path: '/Photos/$id.jpg',
  name: '$id.jpg',
  type: MediaType.image,
  size: 1,
  lastModified: DateTime(2024),
  tagIds: tagIds,
  directoryId: 'dir',
);

TagEntity tagDef(String id) =>
    TagEntity(id: id, name: id, color: 0xFF2196F3, createdAt: DateTime(2024));

void main() {
  group('ClearTagsUseCase', () {
    test('clears assignments before definitions', () async {
      final log = <String>[];
      final directories = _FakeDirectories([
        directory('d1', ['a']),
        directory('d2', const []),
      ], log);
      final mediaItems = _FakeMedia([
        media('m1', ['a']),
        media('m2', const []),
      ], log);
      final tags = _FakeTags([tagDef('a'), tagDef('b')], log);
      final useCase = ClearTagsUseCase(
        tagRepository: tags,
        clearTagAssignmentsUseCase: ClearTagAssignmentsUseCase(
          directoryRepository: directories,
          mediaRepository: mediaItems,
        ),
      );

      await useCase();

      // Assignments went first (only the tagged records were rewritten),
      // definitions last.
      expect(log, ['directories:d1', 'media:m1', 'clearTags']);
      expect(directories.directories.every((d) => d.tagIds.isEmpty), isTrue);
      expect(mediaItems.items.every((m) => m.tagIds.isEmpty), isTrue);
      expect(tags.tags, isEmpty);
    });

    test('still clears definitions when nothing is assigned', () async {
      final log = <String>[];
      final directories = _FakeDirectories([directory('d1', const [])], log);
      final mediaItems = _FakeMedia([media('m1', const [])], log);
      final tags = _FakeTags([tagDef('a')], log);
      final useCase = ClearTagsUseCase(
        tagRepository: tags,
        clearTagAssignmentsUseCase: ClearTagAssignmentsUseCase(
          directoryRepository: directories,
          mediaRepository: mediaItems,
        ),
      );

      await useCase();

      // No batch work was needed, but the definitions still go.
      expect(directories.batchCalls, 0);
      expect(mediaItems.batchCalls, 0);
      expect(log, ['clearTags']);
      expect(tags.tags, isEmpty);
    });

    test(
      'a failed assignment batch aborts before definitions are deleted',
      () async {
        final log = <String>[];
        final directories = _FakeDirectories(
          [
            directory('d1', ['a']),
          ],
          log,
          const {'d1': 'disk error'},
        );
        final mediaItems = _FakeMedia([
          media('m1', ['a']),
        ], log);
        final tags = _FakeTags([tagDef('a'), tagDef('b')], log);
        final useCase = ClearTagsUseCase(
          tagRepository: tags,
          clearTagAssignmentsUseCase: ClearTagAssignmentsUseCase(
            directoryRepository: directories,
            mediaRepository: mediaItems,
          ),
        );

        await expectLater(
          useCase(),
          throwsA(isA<ClearTagAssignmentsException>()),
        );

        // Definitions survive because the failed directory row still references
        // them; clearTags was never reached.
        expect(log.contains('clearTags'), isFalse);
        expect(tags.tags.map((t) => t.id), ['a', 'b']);
        expect(directories.directories.single.tagIds, ['a']);
      },
    );

    test('successful batches delete definitions exactly once', () async {
      final log = <String>[];
      final directories = _FakeDirectories([
        directory('d1', ['a']),
      ], log);
      final mediaItems = _FakeMedia([
        media('m1', ['a']),
      ], log);
      final tags = _FakeTags([tagDef('a')], log);
      final useCase = ClearTagsUseCase(
        tagRepository: tags,
        clearTagAssignmentsUseCase: ClearTagAssignmentsUseCase(
          directoryRepository: directories,
          mediaRepository: mediaItems,
        ),
      );

      await useCase();

      expect(log, ['directories:d1', 'media:m1', 'clearTags']);
      expect(log.where((entry) => entry == 'clearTags').length, 1);
      expect(tags.tags, isEmpty);
    });
  });
}
