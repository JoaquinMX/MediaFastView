import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/utils/batch_update_result.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_media_counts.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/tagging/domain/use_cases/clear_tag_assignments_use_case.dart';

import '../../presentation/tag_view_model_fakes.dart';

TagEntity tagDef(String id) =>
    TagEntity(id: id, name: id, color: 0xFF2196F3, createdAt: DateTime(2024));

class _FakeDirectories implements DirectoryRepository {
  _FakeDirectories(this.directories, [Map<String, String>? failures])
    : failures = failures ?? const <String, String>{};

  List<DirectoryEntity> directories;
  final Map<String, String> failures;
  int batchCalls = 0;
  Map<String, List<String>>? lastPayload;

  /// When set, [getDirectories] reports started and waits on this gate.
  Completer<List<DirectoryEntity>>? readGate;
  bool readStarted = false;

  @override
  Future<List<DirectoryEntity>> getDirectories() async {
    readStarted = true;
    final gate = readGate;
    if (gate != null) {
      return gate.future;
    }
    return List<DirectoryEntity>.unmodifiable(directories);
  }

  @override
  Future<BatchUpdateResult> updateDirectoryTagsBatch(
    Map<String, List<String>> directoryTags,
  ) async {
    batchCalls++;
    lastPayload = Map<String, List<String>>.from(directoryTags);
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
  _FakeMedia(this.items, [Map<String, String>? failures])
    : failures = failures ?? const <String, String>{};

  List<MediaEntity> items;
  final Map<String, String> failures;
  int batchCalls = 0;
  Map<String, List<String>>? lastPayload;

  /// When set, [getAllMedia] reports started and waits on this gate.
  Completer<List<MediaEntity>>? readGate;
  bool readStarted = false;

  @override
  Future<List<MediaEntity>> getAllMedia() async {
    readStarted = true;
    final gate = readGate;
    if (gate != null) {
      return gate.future;
    }
    return List<MediaEntity>.unmodifiable(items);
  }

  @override
  Future<BatchUpdateResult> updateMediaTagsBatch(
    Map<String, List<String>> mediaTags,
  ) async {
    batchCalls++;
    lastPayload = Map<String, List<String>>.from(mediaTags);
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

void main() {
  group('ClearTagAssignmentsUseCase', () {
    test(
      'clears tagged records, leaves untagged alone, keeps definitions',
      () async {
        final directories = _FakeDirectories([
          directory('d-tagged', ['a']),
          directory('d-plain', const []),
        ]);
        final mediaItems = _FakeMedia([
          media('m-tagged', ['a', 'b']),
          media('m-plain', const []),
        ]);
        // Tag definitions live elsewhere; clearing assignments must not drop them.
        final tags = FakeTagRepository([tagDef('a'), tagDef('b')]);
        final useCase = ClearTagAssignmentsUseCase(
          directoryRepository: directories,
          mediaRepository: mediaItems,
        );

        await useCase();

        expect(directories.directories.map((d) => d.tagIds), [
          isEmpty,
          isEmpty,
        ]);
        expect(mediaItems.items.map((m) => m.tagIds), [isEmpty, isEmpty]);
        // Untagged records were never in a payload: at most one batch each, and
        // the directory payload names only the tagged directory.
        expect(directories.batchCalls, 1);
        expect(directories.lastPayload!.keys, ['d-tagged']);
        expect(mediaItems.batchCalls, 1);
        expect(mediaItems.lastPayload!.keys, ['m-tagged']);
        // Definitions untouched.
        expect(tags.tags.map((t) => t.id), ['a', 'b']);
      },
    );

    test('makes zero directory batch calls when nothing is tagged', () async {
      final directories = _FakeDirectories([
        directory('d1', const []),
        directory('d2', const []),
      ]);
      final mediaItems = _FakeMedia([media('m1', const [])]);
      final useCase = ClearTagAssignmentsUseCase(
        directoryRepository: directories,
        mediaRepository: mediaItems,
      );

      await useCase();

      expect(directories.batchCalls, 0);
      expect(directories.lastPayload, isNull);
      expect(mediaItems.batchCalls, 0);
    });

    test(
      'makes zero media batch calls when only directories are tagged',
      () async {
        final directories = _FakeDirectories([
          directory('d1', ['a']),
        ]);
        final mediaItems = _FakeMedia([media('m1', const [])]);
        final useCase = ClearTagAssignmentsUseCase(
          directoryRepository: directories,
          mediaRepository: mediaItems,
        );

        await useCase();

        expect(directories.batchCalls, 1);
        expect(directories.lastPayload!.keys, ['d1']);
        expect(mediaItems.batchCalls, 0);
        expect(directories.directories.single.tagIds, isEmpty);
      },
    );

    test('does nothing on an empty library', () async {
      final directories = _FakeDirectories(const []);
      final mediaItems = _FakeMedia(const []);
      final useCase = ClearTagAssignmentsUseCase(
        directoryRepository: directories,
        mediaRepository: mediaItems,
      );

      await useCase();

      expect(directories.batchCalls, 0);
      expect(mediaItems.batchCalls, 0);
    });

    test('discovers directories and media in one concurrent group', () async {
      final directories = _FakeDirectories([
        directory('d1', ['a']),
      ]);
      final mediaItems = _FakeMedia([
        media('m1', ['a']),
      ]);
      directories.readGate = Completer<List<DirectoryEntity>>();
      mediaItems.readGate = Completer<List<MediaEntity>>();
      final useCase = ClearTagAssignmentsUseCase(
        directoryRepository: directories,
        mediaRepository: mediaItems,
      );

      final pending = useCase();
      // Let both discovery reads start. Serial reads would leave the second
      // unstarted while the first waits on its gate.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(directories.readStarted, isTrue);
      expect(mediaItems.readStarted, isTrue);

      directories.readGate!.complete(directories.directories);
      mediaItems.readGate!.complete(mediaItems.items);
      await pending;

      expect(directories.batchCalls, 1);
      expect(mediaItems.batchCalls, 1);
    });

    test(
      'directory batch partial failure throws and keeps definitions',
      () async {
        final directories = _FakeDirectories(
          [
            directory('d-ok', ['a']),
            directory('d-bad', ['a']),
          ],
          const {'d-bad': 'disk error'},
        );
        final mediaItems = _FakeMedia([
          media('m-ok', ['a']),
        ]);
        final tags = FakeTagRepository([tagDef('a'), tagDef('b')]);
        final useCase = ClearTagAssignmentsUseCase(
          directoryRepository: directories,
          mediaRepository: mediaItems,
        );

        ClearTagAssignmentsException? caught;
        try {
          await useCase();
        } on ClearTagAssignmentsException catch (error) {
          caught = error;
        }
        expect(caught, isNotNull);
        expect(caught!.directoryFailures, {'d-bad': 'disk error'});
        expect(caught.failedIds, contains('d-bad'));
        expect(caught.toString(), contains('d-bad'));
        // Both batches are attempted in order even when the first fails.
        expect(directories.batchCalls, 1);
        expect(mediaItems.batchCalls, 1);
        // Successful rows were cleared through the real fake state; the failed
        // row retains its references, so definitions must stay.
        expect(
          directories.directories.firstWhere((d) => d.id == 'd-ok').tagIds,
          isEmpty,
        );
        expect(
          directories.directories.firstWhere((d) => d.id == 'd-bad').tagIds,
          ['a'],
        );
        expect(mediaItems.items.single.tagIds, isEmpty);
        expect(tags.tags.map((t) => t.id), ['a', 'b']);
      },
    );

    test('media batch partial failure throws and keeps definitions', () async {
      final directories = _FakeDirectories([
        directory('d-ok', ['a']),
      ]);
      final mediaItems = _FakeMedia(
        [
          media('m-ok', ['a']),
          media('m-bad', ['b']),
        ],
        const {'m-bad': 'locked row'},
      );
      final tags = FakeTagRepository([tagDef('a'), tagDef('b')]);
      final useCase = ClearTagAssignmentsUseCase(
        directoryRepository: directories,
        mediaRepository: mediaItems,
      );

      ClearTagAssignmentsException? caught;
      try {
        await useCase();
      } on ClearTagAssignmentsException catch (error) {
        caught = error;
      }
      expect(caught, isNotNull);
      expect(caught!.mediaFailures, {'m-bad': 'locked row'});
      expect(caught.failedIds, contains('m-bad'));
      expect(caught.toString(), contains('m-bad'));
      expect(directories.batchCalls, 1);
      expect(mediaItems.batchCalls, 1);
      expect(directories.directories.single.tagIds, isEmpty);
      expect(
        mediaItems.items.firstWhere((m) => m.id == 'm-ok').tagIds,
        isEmpty,
      );
      expect(mediaItems.items.firstWhere((m) => m.id == 'm-bad').tagIds, ['b']);
      expect(tags.tags.map((t) => t.id), ['a', 'b']);
    });
  });
}
