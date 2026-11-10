import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/tag_model.dart';
import 'package:media_fast_view/features/tagging/data/isar/isar_tag_data_source.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';

import 'real_isar_test_support.dart';

/// Executes the real [IsarTagCollectionStore] adapter against a real Isar
/// instance: the in-memory stores used elsewhere never run the
/// `where().profileIdEqualTo` / `where().tagIdEqualTo` query clauses, so only
/// these tests prove the indexed read and scoped-delete paths return and
/// remove the right rows.
void main() {
  setUpAll(ensureIsarCoreInitialized);

  late Directory directory;
  late IsarDatabase database;
  late IsarTagCollectionStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tag-store-');
    database = IsarDatabase(
      schemas: const [
        TagCollectionSchema,
        MediaCollectionSchema,
        DirectoryCollectionSchema,
      ],
      name: 'tag-store',
      directoryResolver: () async => directory,
    );
    await database.open();
    store = IsarTagCollectionStore(database);
  });

  tearDown(() async {
    await database.close();
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  TagCollection tag(String tagId, String profileId, {String? name}) {
    return TagModel(
      id: tagId,
      profileId: profileId,
      name: name ?? 'Tag $tagId',
      color: 0xFF112233,
      createdAt: DateTime.utc(2024, 1, 1),
    ).toCollection();
  }

  test('getByProfileId returns only rows owned by the profile', () async {
    await store.writeTxn(() async {
      await store.putAll([
        tag('tag-a1', 'profile-a'),
        tag('tag-a2', 'profile-a'),
        tag('tag-b1', 'profile-b'),
      ]);
    });

    final rows = await store.getByProfileId('profile-a');

    expect(
      rows.map((row) => row.tagId).toSet(),
      {'tag-a1', 'tag-a2'},
    );
    expect(
      rows.map((row) => row.profileId).toSet(),
      {'profile-a'},
    );
  });

  test('getByProfileId returns empty when the profile owns nothing', () async {
    await store.writeTxn(() async {
      await store.put(tag('tag-b1', 'profile-b'));
    });

    expect(await store.getByProfileId('profile-a'), isEmpty);
  });

  test('getByTagId round-trips the row and misses unknown ids', () async {
    await store.writeTxn(() async {
      await store.put(tag('tag-1', 'profile-a', name: 'Beach'));
    });

    final found = await store.getByTagId('tag-1');
    expect(found, isNotNull);
    expect(found!.tagId, 'tag-1');
    expect(found.name, 'Beach');
    expect(found.profileId, 'profile-a');

    expect(await store.getByTagId('missing'), isNull);
  });

  test('getByTagIds returns every requested row and skips missing ones',
      () async {
    await store.writeTxn(() async {
      await store.putAll([
        tag('tag-1', 'profile-a'),
        tag('tag-2', 'profile-a'),
        tag('tag-3', 'profile-a'),
      ]);
    });

    final rows = await store.getByTagIds(['tag-3', 'tag-1', 'missing']);

    expect(
      rows.map((row) => row.tagId).toSet(),
      {'tag-3', 'tag-1'},
    );
  });

  test('getByTagIds with an empty request loads nothing', () async {
    expect(await store.getByTagIds(const []), isEmpty);
  });

  test('getById round-trips the row and misses unknown ids', () async {
    await store.writeTxn(() async {
      await store.put(tag('tag-1', 'profile-a'));
    });

    final found = await store.getById(tagCollectionIdFromTagId('tag-1'));
    expect(found, isNotNull);
    expect(found!.tagId, 'tag-1');

    expect(await store.getById(tagCollectionIdFromTagId('missing')), isNull);
  });

  test('deleteByProfileId removes only that profile rows', () async {
    await store.writeTxn(() async {
      await store.putAll([
        tag('tag-a1', 'profile-a'),
        tag('tag-a2', 'profile-a'),
        tag('tag-b1', 'profile-b'),
      ]);
    });

    await store.writeTxn(() async {
      await store.deleteByProfileId('profile-a');
    });

    expect(await store.getByProfileId('profile-a'), isEmpty);
    expect(
      (await store.getByProfileId('profile-b'))
          .map((row) => row.tagId)
          .toList(),
      ['tag-b1'],
    );
    expect(
      (await store.getAll()).map((row) => row.tagId).toList(),
      ['tag-b1'],
    );
  });

  test('deleteById removes exactly one row', () async {
    await store.writeTxn(() async {
      await store.putAll([
        tag('tag-1', 'profile-a'),
        tag('tag-2', 'profile-a'),
      ]);
    });

    await store.writeTxn(() async {
      await store.deleteById(tagCollectionIdFromTagId('tag-1'));
    });

    expect(
      (await store.getAll()).map((row) => row.tagId).toList(),
      ['tag-2'],
    );
  });

  test('put replaces the row stored under the same tag id', () async {
    await store.writeTxn(() async {
      await store.put(tag('tag-1', 'profile-a', name: 'Before'));
      await store.put(tag('tag-1', 'profile-a', name: 'After'));
    });

    final rows = await store.getAll();
    expect(rows, hasLength(1));
    expect(rows.single.name, 'After');
  });
}
