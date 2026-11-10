import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/data/models/tag_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_tag_data_source.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';

import '../../../../helpers/in_memory_isar_stores.dart';
import 'real_isar_test_support.dart';

void main() {
  setUpAll(ensureIsarCoreInitialized);

  group('IsarTagDataSource', () {
    late FakeIsarDatabase database;
    late InMemoryTagCollectionStore tagStore;
    late InMemoryDirectoryCollectionStore directoryStore;
    late InMemoryMediaCollectionStore mediaStore;
    late IsarTagDataSource dataSource;

    setUp(() {
      database = FakeIsarDatabase();
      tagStore = InMemoryTagCollectionStore();
      directoryStore = InMemoryDirectoryCollectionStore();
      mediaStore = InMemoryMediaCollectionStore();
      dataSource = IsarTagDataSource(
        database,
        profileId: 'profile-1',
        tagStoreBuilder: (_) => tagStore,
        directoryStoreBuilder: (_) => directoryStore,
        mediaStoreBuilder: (_) => mediaStore,
      );
    });

    TagModel _buildTag(String id) {
      return TagModel(
        id: id,
        profileId: 'profile-1',
        name: 'Tag $id',
        color: 0xFF000000 + id.hashCode,
        createdAt: DateTime.utc(2024, 1, 1),
      );
    }

    DirectoryModel _buildDirectory(String id, {List<String>? tagIds}) {
      return DirectoryModel(
        id: id,
        path: '/path/$id',
        name: 'Directory $id',
        tagIds: tagIds ?? const <String>[],
        lastModified: DateTime.utc(2024, 2, 1),
      );
    }

    MediaModel _buildMedia(String id, String directoryId,
        {List<String>? tagIds}) {
      return MediaModel(
        id: id,
        path: '/media/$id',
        name: 'Media $id',
        type: MediaType.image,
        size: 1024,
        lastModified: DateTime.utc(2024, 3, 1),
        tagIds: tagIds ?? const <String>[],
        directoryId: directoryId,
      );
    }

    Future<void> _seedTags(List<TagModel> tags) async {
      await tagStore.putAll(tags.map((tag) => tag.toCollection()).toList());
    }

    test('returns empty list when no tags persisted', () async {
      final tags = await dataSource.getTags();

      expect(tags, isEmpty);
    });

    test('addTag stores tag data', () async {
      final model = _buildTag('tag-1');

      await dataSource.addTag(model);

      final tags = await dataSource.getTags();
      expect(tags, equals(<TagModel>[model]));
    });

    test('saveTags replaces existing entries', () async {
      await dataSource.saveTags(<TagModel>[_buildTag('tag-1')]);

      final replacement = _buildTag('tag-2');
      await dataSource.saveTags(<TagModel>[replacement]);

      final tags = await dataSource.getTags();
      expect(tags, equals(<TagModel>[replacement]));
    });

    test('updateTag overwrites persisted values', () async {
      final original = _buildTag('tag-1');
      await dataSource.addTag(original);

      final updated = original.copyWith(name: 'Updated');
      await dataSource.updateTag(updated);

      final tags = await dataSource.getTags();
      expect(tags, equals(<TagModel>[updated]));
    });

    test('removeTag deletes the specified tag', () async {
      final tagA = _buildTag('tag-1');
      final tagB = _buildTag('tag-2');
      await dataSource.saveTags(<TagModel>[tagA, tagB]);

      await dataSource.removeTag(tagA.id);

      final tags = await dataSource.getTags();
      expect(tags, equals(<TagModel>[tagB]));
    });

    test('removeTag refuses a row whose tagId differs from the derived key',
        () async {
      final key = tagCollectionIdFromTagId('tag-1');
      tagStore.seedAt(key, _buildTag('other-tag').toCollection());
      expect((await tagStore.getById(key))?.tagId, 'other-tag');

      await dataSource.removeTag('tag-1');

      expect((await tagStore.getById(key))?.tagId, 'other-tag');
      expect(
        (await tagStore.getByProfileId('profile-1'))
            .map((tag) => tag.tagId)
            .toList(),
        <String>['other-tag'],
      );
    });

    test('getTagsForMedia resolves tag models in stored order', () async {
      final tagA = _buildTag('tag-a');
      final tagB = _buildTag('tag-b');
      final tagC = _buildTag('tag-c');
      await _seedTags(<TagModel>[tagA, tagB, tagC]);

      final media = _buildMedia(
        'media-1',
        'dir-1',
        tagIds: <String>[tagC.id, tagA.id],
      );
      await mediaStore.put(media.toCollection());

      final tags = await dataSource.getTagsForMedia(media.id);

      expect(tags, equals(<TagModel>[tagC, tagA]));
    });

    test('getTagsForDirectory resolves tag models in stored order', () async {
      final tagA = _buildTag('tag-a');
      final tagB = _buildTag('tag-b');
      await _seedTags(<TagModel>[tagA, tagB]);

      final directory = _buildDirectory(
        'dir-1',
        tagIds: <String>[tagB.id, 'missing', tagA.id],
      );
      await directoryStore.put(directory.toCollection());

      final tags = await dataSource.getTagsForDirectory(directory.id);

      expect(tags, equals(<TagModel>[tagB, tagA]));
    });

    test('returns empty list when media has no tags', () async {
      final media = _buildMedia('media-1', 'dir-1');
      await mediaStore.put(media.toCollection());

      final tags = await dataSource.getTagsForMedia(media.id);

      expect(tags, isEmpty);
    });

    test('returns empty list when directory not found', () async {
      final tags = await dataSource.getTagsForDirectory('unknown');

      expect(tags, isEmpty);
    });

    test('getTags orders names with case-sensitive Dart comparison', () async {
      await _seedTags(<TagModel>[
        _buildTag('tag-cherry').copyWith(name: 'cherry'),
        _buildTag('tag-banana').copyWith(name: 'banana'),
        _buildTag('tag-apple').copyWith(name: 'Apple'),
      ]);

      final tags = await dataSource.getTags();

      // Dart code-unit order ('A' < 'b' < 'c'): a database sort must never
      // silently replace this.
      expect(
        tags.map((tag) => tag.name).toList(),
        <String>['Apple', 'banana', 'cherry'],
      );
    });

    test('getTags returns only this profile tags', () async {
      await _seedTags(<TagModel>[_buildTag('tag-1')]);
      await tagStore.put(
        _buildTag('tag-foreign').copyWith(profileId: 'profile-2').toCollection(),
      );

      final tags = await dataSource.getTags();

      expect(tags.map((tag) => tag.id).toList(), <String>['tag-1']);
    });

    test('getTagsForMedia drops tags owned by another profile', () async {
      final own = _buildTag('tag-own');
      final foreign = _buildTag('tag-foreign').copyWith(
        profileId: 'profile-2',
      );
      await _seedTags(<TagModel>[own]);
      await tagStore.put(foreign.toCollection());

      final media = _buildMedia(
        'media-1',
        'dir-1',
        tagIds: <String>[foreign.id, own.id],
      );
      await mediaStore.put(media.toCollection());

      final tags = await dataSource.getTagsForMedia(media.id);

      expect(tags, equals(<TagModel>[own]));
    });

    test('getTagsForMedia skips tag ids with no stored row', () async {
      final own = _buildTag('tag-own');
      await _seedTags(<TagModel>[own]);

      final media = _buildMedia(
        'media-1',
        'dir-1',
        tagIds: <String>['missing', own.id],
      );
      await mediaStore.put(media.toCollection());

      final tags = await dataSource.getTagsForMedia(media.id);

      expect(tags, equals(<TagModel>[own]));
    });

    test('returns empty list when media not found', () async {
      final tags = await dataSource.getTagsForMedia('unknown');

      expect(tags, isEmpty);
    });

    test('saveTags with an empty list clears only this profile tags',
        () async {
      await dataSource.saveTags(<TagModel>[_buildTag('tag-1')]);
      await tagStore.put(
        _buildTag('tag-foreign').copyWith(profileId: 'profile-2').toCollection(),
      );

      await dataSource.saveTags(const <TagModel>[]);

      expect(await dataSource.getTags(), isEmpty);
      expect(
        (await tagStore.getByProfileId('profile-2'))
            .map((tag) => tag.tagId)
            .toList(),
        <String>['tag-foreign'],
      );
    });

    test('clearTags preserves another profile tags', () async {
      await dataSource.saveTags(<TagModel>[_buildTag('tag-1')]);
      await tagStore.put(
        _buildTag('tag-foreign').copyWith(profileId: 'profile-2').toCollection(),
      );

      await dataSource.clearTags();

      expect(await dataSource.getTags(), isEmpty);
      expect(
        (await tagStore.getByProfileId('profile-2'))
            .map((tag) => tag.tagId)
            .toList(),
        <String>['tag-foreign'],
      );
    });
  });

  group('IsarTagDataSource removeTag ownership guard (real Isar)', () {
    late Directory directory;
    late IsarDatabase database;
    late IsarTagDataSource dataSource;
    late IsarTagDataSource foreignDataSource;

    TagModel tag(String id, String profileId) {
      return TagModel(
        id: id,
        profileId: profileId,
        name: 'Tag $id',
        color: 0xFF112233,
        createdAt: DateTime.utc(2024, 1, 1),
      );
    }

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('tag-remove-guard-');
      database = IsarDatabase(
        schemas: const [
          TagCollectionSchema,
          MediaCollectionSchema,
          DirectoryCollectionSchema,
        ],
        name: 'tag-remove-guard',
        directoryResolver: () async => directory,
      );
      dataSource = IsarTagDataSource(database, profileId: 'profile-1');
      foreignDataSource = IsarTagDataSource(database, profileId: 'profile-2');
    });

    tearDown(() async {
      await database.close();
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });

    test('removes a tag owned by this profile', () async {
      await dataSource.addTag(tag('tag-own', 'profile-1'));
      await dataSource.addTag(tag('tag-keep', 'profile-1'));

      await dataSource.removeTag('tag-own');

      expect(
        (await dataSource.getTags()).map((tag) => tag.id).toList(),
        <String>['tag-keep'],
      );
    });

    test('leaves a foreign-profile tag intact', () async {
      await foreignDataSource.addTag(tag('tag-foreign', 'profile-2'));

      await dataSource.removeTag('tag-foreign');

      expect(
        (await foreignDataSource.getTags()).map((tag) => tag.id).toList(),
        <String>['tag-foreign'],
      );
      expect(await dataSource.getTags(), isEmpty);
    });

    test('missing id is a no-op that keeps existing tags', () async {
      await dataSource.addTag(tag('tag-own', 'profile-1'));

      await dataSource.removeTag('missing');

      expect(
        (await dataSource.getTags()).map((tag) => tag.id).toList(),
        <String>['tag-own'],
      );
    });
  });
}
