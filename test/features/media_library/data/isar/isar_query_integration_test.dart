import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:media_fast_view/core/services/isar_database.dart';
import 'package:media_fast_view/features/media_library/data/isar/directory_collection.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_directory_cover_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_data_source.dart';
import 'package:media_fast_view/features/media_library/data/isar/isar_media_query.dart';
import 'package:media_fast_view/features/media_library/data/isar/media_collection.dart';
import 'package:media_fast_view/features/media_library/data/models/directory_model.dart';
import 'package:media_fast_view/features/media_library/data/models/media_model.dart';
import 'package:media_fast_view/features/media_library/data/models/tag_model.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_cover_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_query.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/paged_media_repository.dart';
import 'package:media_fast_view/features/tagging/data/isar/tag_collection.dart';
import 'package:path/path.dart' as p;

import '../../../../helpers/in_memory_isar_stores.dart';

const String _profile = 'profile-1';
const String _otherProfile = 'profile-2';

void main() {
  group('Isar cached query integration', () {
    late FakeIsarDatabase database;
    late InMemoryDirectoryCollectionStore directoryStore;
    late InMemoryMediaCollectionStore mediaStore;
    late InMemoryTagCollectionStore tagStore;
    late IsarMediaDataSource dataSource;

    MediaModel buildMedia({
      required String id,
      required String directoryId,
      required String directoryPath,
      required String name,
      MediaType type = MediaType.image,
      int size = 100,
      DateTime? lastModified,
      List<String> tagIds = const <String>[],
    }) {
      return MediaModel(
        id: id,
        path: '$directoryPath/$id',
        name: name,
        type: type,
        size: size,
        lastModified: lastModified ?? DateTime.utc(2024, 1, 1),
        tagIds: tagIds,
        directoryId: directoryId,
      );
    }

    setUp(() async {
      database = FakeIsarDatabase();
      directoryStore = InMemoryDirectoryCollectionStore();
      mediaStore = InMemoryMediaCollectionStore();
      tagStore = InMemoryTagCollectionStore();
      dataSource = IsarMediaDataSource(
        database,
        profileId: _profile,
        mediaStoreBuilder: (_) => mediaStore,
        directoryStoreBuilder: (_) => directoryStore,
        tagStoreBuilder: (_) => tagStore,
      );

      Future<void> seedTag(String tagId, String owner) async {
        await tagStore.put(
          TagModel(
            id: tagId,
            profileId: owner,
            name: tagId,
            color: 0xFF000000,
            createdAt: DateTime.utc(2024, 1, 1),
          ).toCollection(),
        );
      }

      for (final tagId in <String>['t1', 't2', 't3']) {
        await seedTag(tagId, _profile);
      }
      await seedTag('fx', _otherProfile);
      // 'ghost' is deliberately never seeded: assignments to deleted tags are
      // retained on read, not treated as foreign.

      Future<void> seedDirectory(String id, String path, String owner) async {
        await directoryStore.put(
          DirectoryModel(
            id: id,
            path: path,
            name: 'Directory $id',
            profileIds: <String>[owner],
            lastModified: DateTime.utc(2024, 1, 1),
          ).toCollection(),
        );
      }

      await seedDirectory('dir-a', '/lib/a', _profile);
      await seedDirectory('dir-b', '/lib/b', _profile);
      await seedDirectory('dir-c', '/lib/c', _otherProfile);

      final rows = <MediaModel>[
        buildMedia(
          id: 'm-apple',
          directoryId: 'dir-a',
          directoryPath: '/lib/a',
          name: 'Apple.jpg',
          size: 100,
          lastModified: DateTime.utc(2024, 1, 3),
          tagIds: const <String>['t1'],
        ),
        buildMedia(
          id: 'm-banana',
          directoryId: 'dir-a',
          directoryPath: '/lib/a',
          name: 'banana.PNG',
          size: 200,
          lastModified: DateTime.utc(2024, 1, 2),
          tagIds: const <String>['t1', 't2'],
        ),
        buildMedia(
          id: 'm-cherry',
          directoryId: 'dir-a',
          directoryPath: '/lib/a',
          name: 'CHERRY.jpg',
          size: 300,
          lastModified: DateTime.utc(2024, 1, 1),
        ),
        buildMedia(
          id: 'm-dup-a',
          directoryId: 'dir-a',
          directoryPath: '/lib/a',
          name: 'same.jpg',
          type: MediaType.video,
          size: 400,
          lastModified: DateTime.utc(2024, 1, 4),
          tagIds: const <String>['t2'],
        ),
        buildMedia(
          id: 'm-dup-b',
          directoryId: 'dir-a',
          directoryPath: '/lib/a',
          name: 'Same.JPG',
          type: MediaType.video,
          size: 500,
          lastModified: DateTime.utc(2024, 1, 4),
          tagIds: const <String>['ghost'],
        ),
        buildMedia(
          id: 'm-clip',
          directoryId: 'dir-a',
          directoryPath: '/lib/a',
          name: 'clip.mp4',
          type: MediaType.video,
          size: 50,
          lastModified: DateTime.utc(2024, 1, 5),
          tagIds: const <String>['fx'],
        ),
        buildMedia(
          id: 'm-doc',
          directoryId: 'dir-b',
          directoryPath: '/lib/b',
          name: 'notes.txt',
          type: MediaType.text,
          size: 10,
          lastModified: DateTime.utc(2024, 1, 6),
          tagIds: const <String>['t3'],
        ),
        buildMedia(
          id: 'm-other',
          directoryId: 'dir-c',
          directoryPath: '/lib/c',
          name: 'other.jpg',
          size: 10,
          lastModified: DateTime.utc(2024, 1, 7),
        ),
      ];
      for (final row in rows) {
        await mediaStore.put(row.toCollection());
      }
    });

    List<String> idsOf(List<MediaEntity> items) => <String>[
      for (final item in items) item.id,
    ];

    List<String> idsOfModels(List<MediaModel> items) => <String>[
      for (final item in items) item.id,
    ];

    test('selects exact multi-page outcomes with global ordering', () async {
      const query = MediaQuery(pageSize: 2);
      final first = await dataSource.queryMediaPage(query);
      final second = await dataSource.queryMediaPage(
        query.copyWith(pageIndex: 1),
      );
      final third = await dataSource.queryMediaPage(
        query.copyWith(pageIndex: 2),
      );
      final fourth = await dataSource.queryMediaPage(
        query.copyWith(pageIndex: 3),
      );
      final pastEnd = await dataSource.queryMediaPage(
        query.copyWith(pageIndex: 4),
      );

      expect(first.totalCount, 7);
      expect(idsOf(first.items), <String>['m-apple', 'm-banana']);
      expect(idsOf(second.items), <String>['m-cherry', 'm-clip']);
      expect(idsOf(third.items), <String>['m-doc', 'm-dup-a']);
      expect(idsOf(fourth.items), <String>['m-dup-b']);
      expect(pastEnd.items, isEmpty);
      expect(pastEnd.totalCount, 7);
      expect(first.hasNext, isTrue);
      expect(fourth.hasNext, isFalse);
      // Equal keys ('same.jpg' vs 'Same.JPG') order by unique id.
      expect(third.items.last.id, 'm-dup-a');
      expect(fourth.items.single.id, 'm-dup-b');
      // Every page of one query shares its generation.
      expect(second.generation, first.generation);
      expect(third.generation, first.generation);
    });

    test('search matches mixed-case names case-insensitively', () async {
      final jpg = await dataSource.queryMediaPage(
        const MediaQuery(search: 'JPG', pageSize: 50),
      );
      expect(idsOf(jpg.items), <String>[
        'm-apple',
        'm-cherry',
        'm-dup-a',
        'm-dup-b',
      ]);

      final apple = await dataSource.queryMediaPage(
        const MediaQuery(search: 'apple', pageSize: 50),
      );
      expect(idsOf(apple.items), <String>['m-apple']);

      final sparse = await dataSource.queryMediaPage(
        const MediaQuery(search: 'zzz-no-match', pageSize: 50),
      );
      expect(sparse.items, isEmpty);
      expect(sparse.totalCount, 0);
    });

    test('sparse filters return empty pages with zero totals', () async {
      final unknownTag = await dataSource.queryMediaPage(
        const MediaQuery(tagIds: <String>['no-such-tag'], pageSize: 50),
      );
      expect(unknownTag.items, isEmpty);
      expect(unknownTag.totalCount, 0);

      final audio = await dataSource.queryMediaPage(
        const MediaQuery(types: <MediaType>{MediaType.audio}, pageSize: 50),
      );
      expect(audio.items, isEmpty);
      expect(audio.totalCount, 0);
    });

    test('profile isolation hides foreign rows and tags', () async {
      final all = await dataSource.queryMediaPage(
        const MediaQuery(pageSize: 50),
      );
      expect(idsOf(all.items), isNot(contains('m-other')));

      final byId = await dataSource.getMediaById('m-other');
      expect(byId, isNull);

      final resolved = await dataSource.resolveMediaByIds(<String>[
        'm-apple',
        'm-other',
        'missing',
      ]);
      expect(idsOfModels(resolved), <String>['m-apple']);

      // The foreign tag is hidden on read ...
      final clip = await dataSource.getMediaById('m-clip');
      expect(clip, isNotNull);
      expect(clip!.tagIds, isEmpty);
      // ... while the unknown (deleted-tag) assignment is retained.
      final dup = await dataSource.getMediaById('m-dup-b');
      expect(dup!.tagIds, <String>['ghost']);
    });

    test('tag OR matches any while AND requires every tag', () async {
      final any = await dataSource.queryMediaPage(
        const MediaQuery(
          tagIds: <String>['t1', 't2'],
          tagMatch: MediaTagMatch.any,
          pageSize: 50,
        ),
      );
      expect(idsOf(any.items), <String>['m-apple', 'm-banana', 'm-dup-a']);

      final every = await dataSource.queryMediaPage(
        const MediaQuery(
          tagIds: <String>['t1', 't2'],
          tagMatch: MediaTagMatch.all,
          pageSize: 50,
        ),
      );
      expect(idsOf(every.items), <String>['m-banana']);
    });

    test('favorites, untagged and type predicates apply', () async {
      final favorites = await dataSource.queryMediaPage(
        MediaQuery(
          favoriteIds: <String>{'m-apple', 'm-doc', 'm-other'},
          onlyFavorites: true,
          pageSize: 50,
        ),
      );
      // m-other is a favorite id but invisible to this profile.
      expect(idsOf(favorites.items), <String>['m-apple', 'm-doc']);

      final untagged = await dataSource.queryMediaPage(
        const MediaQuery(onlyUntagged: true, pageSize: 50),
      );
      // m-clip's only tag is foreign, so its scoped list is empty.
      expect(idsOf(untagged.items), <String>['m-cherry', 'm-clip']);

      final videos = await dataSource.queryMediaPage(
        const MediaQuery(types: <MediaType>{MediaType.video}, pageSize: 50),
      );
      expect(idsOf(videos.items), <String>['m-clip', 'm-dup-a', 'm-dup-b']);
    });

    test('target location restricts the scope', () async {
      final scoped = await dataSource.queryMediaPage(
        const MediaQuery(targetDirectoryPath: '/lib/b', pageSize: 50),
      );
      expect(idsOf(scoped.items), <String>['m-doc']);
      expect(scoped.totalCount, 1);

      final counted = await dataSource.countMedia(
        const MediaQuery(targetDirectoryPath: '/lib/b'),
      );
      expect(counted, 1);
    });

    test('single-id lookup resolves without loading the library', () async {
      final found = await dataSource.getMediaById('m-banana');
      expect(found, isNotNull);
      expect(found!.name, 'banana.PNG');
      expect(found.tagIds, <String>['t1', 't2']);

      expect(await dataSource.getMediaById('missing'), isNull);
    });

    test('id resolution is bounded and skips unknown ids', () async {
      final resolved = await dataSource.resolveMediaByIds(<String>[
        'm-doc',
        'missing',
        'm-doc',
      ]);
      expect(idsOfModels(resolved), <String>['m-doc']);

      expect(
        () => dataSource.resolveMediaByIds(
          List<String>.generate(
            PagedMediaRepository.maxResolvedIds + 1,
            (index) => 'm-$index',
          ),
        ),
        throwsArgumentError,
      );
    });

    test('signed ids resolve through the primary key', () async {
      var signedId = 'm-apple';
      for (var index = 0; index < 10000; index += 1) {
        final candidate = 'signed-$index';
        if (mediaCollectionIdFromMediaId(candidate) < 0) {
          signedId = candidate;
          break;
        }
      }
      expect(mediaCollectionIdFromMediaId(signedId), lessThan(0));

      await mediaStore.put(
        MediaModel(
          id: signedId,
          path: '/lib/a/$signedId',
          name: '$signedId.jpg',
          type: MediaType.image,
          size: 7,
          lastModified: DateTime.utc(2024, 1, 8),
          tagIds: const <String>['t1'],
          directoryId: 'dir-a',
        ).toCollection(),
      );

      final resolved = await dataSource.resolveMediaByIds(<String>[signedId]);
      expect(idsOfModels(resolved), <String>[signedId]);
      expect(await dataSource.getMediaById(signedId), isNotNull);
    });

    test('generation moves on writes', () async {
      final before = await dataSource.queryMediaPage(const MediaQuery());
      await dataSource.updateMediaTags('m-apple', const <String>['t3']);
      final after = await dataSource.queryMediaPage(const MediaQuery());
      expect(after.generation, greaterThan(before.generation));

      final tagged = await dataSource.queryMediaPage(
        const MediaQuery(tagIds: <String>['t3'], pageSize: 50),
      );
      expect(idsOf(tagged.items), contains('m-apple'));
    });

    test('batch tag updates report successes and failures', () async {
      final result = await dataSource.updateMediaTagsBatch(
        <String, List<String>>{
          'm-apple': <String>['t2'],
          'missing': <String>['t1'],
        },
      );
      expect(result.successfulIds, <String>['m-apple']);
      expect(result.failureReasons.keys, contains('missing'));

      final updated = await dataSource.getMediaById('m-apple');
      expect(updated!.tagIds, <String>['t2']);
    });

    test('cover deletion removes the last selection and subtrees', () async {
      final store = InMemoryDirectoryCoverCollectionStore();
      final scoped = IsarDirectoryCoverDataSource(
        database,
        profileId: _profile,
        storeBuilder: (_) => store,
      );

      await scoped.saveCover(
        DirectoryCoverEntity.images(
          directoryPath: '/lib/a',
          sourceFileNames: <String>['one.jpg', 'two.jpg'],
          updatedAt: DateTime(2025),
        ),
      );
      await scoped.removeCoverForSource('/lib/a/one.jpg');
      expect((await scoped.getCover('/lib/a'))?.sourceFileNames, <String>[
        'two.jpg',
      ]);
      // Deleting the final selection deletes the row itself.
      await scoped.removeCoverForSource('/lib/a/two.jpg');
      expect(await scoped.getCover('/lib/a'), isNull);

      await scoped.saveCover(
        DirectoryCoverEntity.images(
          directoryPath: '/lib/a/nested',
          sourceFileNames: <String>['deep.jpg'],
          updatedAt: DateTime(2025),
        ),
      );
      await scoped.removeCoversUnder('/lib/a');
      expect(await scoped.getCover('/lib/a/nested'), isNull);
    });

    test('reads never retain ordering state between calls', () async {
      final first = await dataSource.queryMediaPage(
        const MediaQuery(pageSize: 2),
      );
      final second = await dataSource.queryMediaPage(
        const MediaQuery(pageSize: 2),
      );
      // Pages are computed on demand per query — a repeat returns the same
      // order without any retained cache, and reads never bump the generation.
      expect(idsOf(second.items), idsOf(first.items));
      expect(second.generation, first.generation);
      expect(dataSource.generation, first.generation);
    });

    test('media query value semantics round-trip', () async {
      const query = MediaQuery(
        directoryIds: <String>['dir-a'],
        search: 'Apple',
        tagIds: <String>['t1'],
        pageSize: 10,
      );
      final altered = query.copyWith(pageIndex: 2);
      expect(altered, isNot(equals(query)));
      expect(altered.pageIndex, 2);
      expect(altered.search, 'Apple');
      expect(
        query,
        equals(
          const MediaQuery().copyWith(
            directoryIds: <String>['dir-a'],
            search: () => 'Apple',
            tagIds: <String>['t1'],
            pageSize: 10,
          ),
        ),
      );
    });
  });

  test(
    'native branch selects only single-directory unfiltered queries',
    () {
      // The native index path is selected by predicate shape alone (the
      // store type is checked separately at query time): exactly one
      // directory id with no computed predicates. This runs everywhere,
      // unlike the skipped native round-trips below, so the branch
      // selection itself is always verified.
      const friendly = MediaQuery(
        directoryIds: <String>['dir-n'],
        pageSize: 50,
      );
      expect(IsarMediaQuery.isNativeFriendly(friendly), isTrue);

      // Every computed predicate opts out of the native index path ...
      expect(
        IsarMediaQuery.isNativeFriendly(
          friendly.copyWith(directoryPaths: <String>['/lib/n']),
        ),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(
          friendly.copyWith(search: () => 'apple'),
        ),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(
          friendly.copyWith(tagIds: <String>['t1']),
        ),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(
          friendly.copyWith(favoriteIds: () => <String>{'m-apple'}),
        ),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(
          friendly.copyWith(onlyFavorites: true),
        ),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(
          friendly.copyWith(onlyUntagged: true),
        ),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(
          friendly.copyWith(types: <MediaType>{MediaType.video}),
        ),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(
          friendly.copyWith(targetDirectoryPath: () => '/lib/n'),
        ),
        isFalse,
      );
      // ... as does any directory scope other than exactly one id.
      expect(
        IsarMediaQuery.isNativeFriendly(const MediaQuery(pageSize: 50)),
        isFalse,
      );
      expect(
        IsarMediaQuery.isNativeFriendly(
          const MediaQuery(
            directoryIds: <String>['dir-n', 'dir-other'],
            pageSize: 50,
          ),
        ),
        isFalse,
      );

      // Ordering never deselects: the index slice is re-sorted in Dart
      // through the same canonical comparator, so every sort stays eligible.
      for (final field in MediaSortField.values) {
        expect(
          IsarMediaQuery.isNativeFriendly(
            friendly.copyWith(sortField: field),
          ),
          isTrue,
        );
        expect(
          IsarMediaQuery.isNativeFriendly(
            friendly.copyWith(sortField: field, ascending: false),
          ),
          isTrue,
        );
      }
    },
  );

  group('native Isar round-trips', () {
    // The repo's usual core location is the Flutter ephemeral symlink; CI
    // checkouts without a macOS build fall back to the pub-cache dylib so
    // these tests execute instead of skipping. When neither exists the
    // tests skip with the probed locations as evidence.
    final String? corePath = _nativeIsarCorePath();
    final bool canRunNative = Platform.isMacOS && corePath != null;
    final Object? nativeSkip = canRunNative
        ? null
        : 'native Isar core unavailable '
              '(probed Flutter ephemeral symlink and pub-cache '
              'isar_flutter_libs-*/macos/libisar.dylib)';

    setUpAll(() async {
      final String? coreLibrary = corePath;
      if (!canRunNative || coreLibrary == null) {
        return;
      }
      await Isar.initializeIsarCore(
        libraries: <Abi, String>{
          Abi.macosArm64: coreLibrary,
          Abi.macosX64: coreLibrary,
        },
      );
    });

    Future<IsarDatabase> openDatabase() async {
      final directory = await Directory.systemTemp.createTemp(
        'media-native-query-',
      );
      final database = IsarDatabase(
        schemas: const <CollectionSchema<dynamic>>[
          DirectoryCollectionSchema,
          MediaCollectionSchema,
          TagCollectionSchema,
        ],
        name: 'native_query_${DateTime.now().microsecondsSinceEpoch}',
        directoryResolver: () async => directory,
      );
      await database.open();
      addTearDown(() async {
        await database.close();
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });
      return database;
    }

    MediaModel nativeMedia({
      required String id,
      required String name,
      DateTime? lastModified,
      int size = 100,
    }) {
      return MediaModel(
        id: id,
        path: '/lib/n/$id',
        name: name,
        type: MediaType.image,
        size: size,
        lastModified: lastModified ?? DateTime.utc(2024, 1, 1),
        tagIds: const <String>[],
        directoryId: 'dir-n',
      );
    }

    Future<({IsarMediaDataSource dataSource, IsarDatabase database})>
    seedNative() async {
      final database = await openDatabase();
      final isar = database.instance;
      await isar.writeTxn(() async {
        await isar.collection<DirectoryCollection>().putAll(
          <DirectoryCollection>[
            DirectoryModel(
              id: 'dir-n',
              path: '/lib/n',
              name: 'Native',
              profileIds: const <String>[_profile],
              lastModified: DateTime.utc(2024, 1, 1),
            ).toCollection(),
            DirectoryModel(
              id: 'dir-foreign',
              path: '/lib/foreign',
              name: 'Foreign',
              profileIds: const <String>[_otherProfile],
              lastModified: DateTime.utc(2024, 1, 1),
            ).toCollection(),
          ],
        );
        await isar.collection<MediaCollection>().putAll(
          <MediaModel>[
            nativeMedia(
              id: 'n-apple',
              name: 'Apple.jpg',
              lastModified: DateTime.utc(2024, 1, 3),
            ),
            nativeMedia(
              id: 'n-banana',
              name: 'banana.PNG',
              lastModified: DateTime.utc(2024, 1, 2),
            ),
            nativeMedia(
              id: 'n-cherry',
              name: 'CHERRY.jpg',
              lastModified: DateTime.utc(2024, 1, 1),
            ),
            nativeMedia(id: 'n-dup-a', name: 'same.jpg'),
            nativeMedia(id: 'n-dup-b', name: 'Same.JPG'),
            MediaModel(
              id: 'n-foreign',
              path: '/lib/foreign/n-foreign',
              name: 'foreign.jpg',
              type: MediaType.image,
              size: 10,
              lastModified: DateTime.utc(2024, 1, 1),
              tagIds: const <String>[],
              directoryId: 'dir-foreign',
            ),
          ].map((MediaModel model) => model.toCollection()).toList(),
        );
      });
      return (
        dataSource: IsarMediaDataSource(database, profileId: _profile),
        database: database,
      );
    }

    test(
      'native single-directory page matches the in-memory ordering',
      () async {
        final seeded = await seedNative();
        final dataSource = seeded.dataSource;

        // The native where() path (single directory id) ...
        final native = await dataSource.queryMediaPage(
          const MediaQuery(directoryIds: <String>['dir-n'], pageSize: 50),
        );
        // ... against the general path over the same scope (a path scope is
        // a computed predicate, so it never takes the native branch).
        final general = await dataSource.queryMediaPage(
          const MediaQuery(directoryPaths: <String>['/lib/n'], pageSize: 50),
        );

        const expected = <String>[
          'n-apple',
          'n-banana',
          'n-cherry',
          'n-dup-a',
          'n-dup-b',
        ];
        expect(<String>[for (final item in native.items) item.id], expected);
        expect(<String>[for (final item in general.items) item.id], expected);
        expect(native.totalCount, 5);
        expect(general.totalCount, 5);
        expect(general.isTruncated, isFalse);

        final descendingNative = await dataSource.queryMediaPage(
          const MediaQuery(
            directoryIds: <String>['dir-n'],
            ascending: false,
            pageSize: 50,
          ),
        );
        final descendingGeneral = await dataSource.queryMediaPage(
          const MediaQuery(
            directoryPaths: <String>['/lib/n'],
            ascending: false,
            pageSize: 50,
          ),
        );
        // Reversed primary keys, but the unique-id tie-breaker stays
        // ascending so the 'same.jpg' pair never flips.
        const expectedDescending = <String>[
          'n-dup-a',
          'n-dup-b',
          'n-cherry',
          'n-banana',
          'n-apple',
        ];
        expect(<String>[
          for (final item in descendingNative.items) item.id,
        ], expectedDescending);
        expect(<String>[
          for (final item in descendingGeneral.items) item.id,
        ], expectedDescending);
      },
      skip: nativeSkip,
    );

    test('whereDirectoryPage pages the index with exact counts', () async {
      final seeded = await seedNative();
      final store = IsarMediaCollectionStore(seeded.database);

      expect(await store.countByDirectoryId('dir-n'), 5);

      final first = await store.whereDirectoryPage(
        'dir-n',
        offset: 0,
        limit: 2,
        sortField: MediaSortField.name,
        ascending: true,
      );
      expect(
        <String>[for (final row in first) row.mediaId],
        <String>['n-apple', 'n-banana'],
      );
      final second = await store.whereDirectoryPage(
        'dir-n',
        offset: 4,
        limit: 10,
        sortField: MediaSortField.name,
        ascending: true,
      );
      expect(
        <String>[for (final row in second) row.mediaId],
        <String>['n-dup-b'],
      );

      // The store page slices the same canonical ordering the executor
      // produces over the full directory: identical elements in identical
      // positions, so user-visible order never depends on the path taken.
      // Hand-written anchor (name ascending, id tie-break): asserted
      // directly so a comparator regression cannot hide behind a
      // self-consistent executor-vs-store cross-check.
      const expectedOrder = <String>[
        'n-apple',
        'n-banana',
        'n-cherry',
        'n-dup-a',
        'n-dup-b',
      ];
      final allRows = await store.fetchByDirectoryId(
        'dir-n',
        offset: 0,
        limit: 50,
      );
      final executorOrder = const IsarMediaQuery()
          .selectOrdered(<MediaModel>[
            for (final row in allRows) row.toModel(),
          ], const MediaQuery(sortField: MediaSortField.name))
          .map((MediaModel model) => model.id)
          .toList();
      expect(executorOrder, expectedOrder);
      expect(<String>[
        for (final row in first) row.mediaId,
      ], expectedOrder.sublist(0, 2));
      expect(<String>[
        for (final row in second) row.mediaId,
      ], expectedOrder.sublist(4));
      expect(
        await store.whereDirectoryPage(
          'dir-n',
          offset: 5,
          limit: 10,
          sortField: MediaSortField.name,
          ascending: true,
        ),
        isEmpty,
      );
    }, skip: nativeSkip);

    test('profile check gates native reads before counting', () async {
      final dataSource = (await seedNative()).dataSource;

      final foreign = await dataSource.queryMediaPage(
        const MediaQuery(directoryIds: <String>['dir-foreign'], pageSize: 50),
      );
      expect(foreign.items, isEmpty);
      expect(foreign.totalCount, 0);

      expect(
        await dataSource.countMedia(
          const MediaQuery(directoryIds: <String>['dir-foreign']),
        ),
        0,
      );
      expect(await dataSource.getMediaById('n-foreign'), isNull);
    }, skip: nativeSkip);

    test(
      'primary-key cursor pages the whole store in bounded fetches',
      () async {
        final database = await openDatabase();
        final isar = database.instance;
        await isar.writeTxn(() async {
          await isar.collection<DirectoryCollection>().put(
            DirectoryModel(
              id: 'dir-cursor',
              path: '/lib/cursor',
              name: 'Cursor',
              profileIds: const <String>[_profile],
              lastModified: DateTime.utc(2024, 1, 1),
            ).toCollection(),
          );
          await isar.collection<MediaCollection>().putAll(<MediaCollection>[
            for (var index = 0; index < 300; index += 1)
              MediaModel(
                id: 'cursor-$index',
                path: '/lib/cursor/cursor-$index',
                name: 'cursor-$index.jpg',
                type: MediaType.image,
                size: index,
                lastModified: DateTime.utc(2024, 1, 1),
                tagIds: const <String>[],
                directoryId: 'dir-cursor',
              ).toCollection(),
          ]);
        });
        final store = IsarMediaCollectionStore(database);

        final pages = <List<MediaCollection>>[];
        int? cursor;
        while (true) {
          final rows = await store.fetchIdOrdered(afterId: cursor, limit: 256);
          if (rows.isEmpty) {
            break;
          }
          cursor = rows.last.id;
          pages.add(rows);
          if (rows.length < 256) {
            break;
          }
        }

        expect(pages, hasLength(2));
        expect(pages[0], hasLength(256));
        expect(pages[1], hasLength(44));
        final union = <String>{
          for (final page in pages)
            for (final row in page) row.mediaId,
        };
        expect(union, hasLength(300));

        final dataSource = IsarMediaDataSource(database, profileId: _profile);
        expect(await dataSource.countMedia(const MediaQuery()), 300);
        final streamed = <String>[];
        await for (final batch in dataSource.streamMediaBatches()) {
          streamed.addAll(<String>[for (final item in batch) item.id]);
        }
        expect(streamed, hasLength(300));
        expect(streamed.toSet(), union);
      },
      skip: nativeSkip,
    );

    test(
      'native bulk resolve keeps order, visibility and scoped tags',
      () async {
        final database = await openDatabase();
        final isar = database.instance;
        await isar.writeTxn(() async {
          await isar.collection<DirectoryCollection>().putAll(
            <DirectoryCollection>[
              DirectoryModel(
                id: 'dir-n',
                path: '/lib/n',
                name: 'Native',
                profileIds: const <String>[_profile],
                lastModified: DateTime.utc(2024, 1, 1),
              ).toCollection(),
              DirectoryModel(
                id: 'dir-foreign',
                path: '/lib/foreign',
                name: 'Foreign',
                profileIds: const <String>[_otherProfile],
                lastModified: DateTime.utc(2024, 1, 1),
              ).toCollection(),
            ],
          );
          await isar.collection<TagCollection>().putAll(<TagCollection>[
            TagModel(
              id: 't1',
              profileId: _profile,
              name: 't1',
              color: 0xFF000000,
              createdAt: DateTime.utc(2024, 1, 1),
            ).toCollection(),
            TagModel(
              id: 'fx',
              profileId: _otherProfile,
              name: 'fx',
              color: 0xFF000000,
              createdAt: DateTime.utc(2024, 1, 1),
            ).toCollection(),
          ]);
          MediaModel row(String id, String dir, String path, List<String> tags) {
            return MediaModel(
              id: id,
              path: path,
              name: '$id.jpg',
              type: MediaType.image,
              size: 10,
              lastModified: DateTime.utc(2024, 1, 1),
              tagIds: tags,
              directoryId: dir,
            );
          }

          var signedId = 'signed-native-0';
          for (var index = 0; index < 10000; index += 1) {
            final candidate = 'signed-native-$index';
            if (mediaCollectionIdFromMediaId(candidate) < 0) {
              signedId = candidate;
              break;
            }
          }
          expect(mediaCollectionIdFromMediaId(signedId), lessThan(0));
          await isar.collection<MediaCollection>().putAll(<MediaCollection>[
            row('n-a', 'dir-n', '/lib/n/n-a', const <String>['t1', 'fx'])
                .toCollection(),
            row('n-b', 'dir-n', '/lib/n/n-b', const <String>[]).toCollection(),
            row(signedId, 'dir-n', '/lib/n/$signedId', const <String>['t1'])
                .toCollection(),
            row(
              'n-stray',
              'dir-n',
              '/elsewhere/n-stray',
              const <String>[],
            ).toCollection(),
            row(
              'n-foreign',
              'dir-foreign',
              '/lib/foreign/n-foreign',
              const <String>[],
            ).toCollection(),
          ]);
        });
        final dataSource = IsarMediaDataSource(database, profileId: _profile);

        // Exact first-occurrence order through the native bulk path, with
        // missing, duplicate, stray-path and foreign-profile rows skipped.
        final resolved = await dataSource.resolveMediaByIds(<String>[
          'n-b',
          'missing',
          'n-a',
          'n-b',
          'n-stray',
          'n-foreign',
        ]);
        expect(
          <String>[for (final model in resolved) model.id],
          <String>['n-b', 'n-a'],
        );
        // Foreign tag hidden on the scoped read ...
        expect(resolved[1].tagIds, <String>['t1']);
        // ... while the stored row keeps it (real prod path, not a mock).
        final stored = await isar
            .collection<MediaCollection>()
            .get(mediaCollectionIdFromMediaId('n-a'));
        expect(stored!.tagIds, containsAll(<String>['t1', 'fx']));

        // Signed primary keys resolve through the same bulk path: the seeded
        // signed row lives under the profile root, so it stays visible.
        var signedTarget = 'signed-native-0';
        for (var index = 0; index < 10000; index += 1) {
          final candidate = 'signed-native-$index';
          if (mediaCollectionIdFromMediaId(candidate) < 0) {
            signedTarget = candidate;
            break;
          }
        }
        expect(mediaCollectionIdFromMediaId(signedTarget), lessThan(0));
        final signedResolved = await dataSource.resolveMediaByIds(
          <String>[signedTarget],
        );
        expect(
          <String>[for (final model in signedResolved) model.id],
          <String>[signedTarget],
        );

        expect(
          () => dataSource.resolveMediaByIds(
            List<String>.generate(
              PagedMediaRepository.maxResolvedIds + 1,
              (index) => 'n-$index',
            ),
          ),
          throwsArgumentError,
        );
        unawaited(database.close());
      },
      skip: nativeSkip,
    );

    test('native remove uses deletion counts without probes', () async {
      final seeded = await seedNative();
      final database = seeded.database;
      final dataSource = seeded.dataSource;
      final before = dataSource.generation;

      await dataSource.removeMediaByIds(const <String>['absent-1']);
      expect(dataSource.generation, before);
      expect(await dataSource.getMediaById('n-apple'), isNotNull);

      await dataSource.removeMediaByIds(
        const <String>['n-apple', 'absent-2', 'n-apple'],
      );
      expect(dataSource.generation, greaterThan(before));
      expect(await dataSource.getMediaById('n-apple'), isNull);
      expect(await dataSource.getMediaById('n-banana'), isNotNull);
      unawaited(database.close());
    }, skip: nativeSkip);

    test('native migrate drains legacy bucket in bounded batches', () async {
      final database = await openDatabase();
      final isar = database.instance;
      const int legacyCount = 600;
      // Unrelated signed-key rows interleaved by id order: they must survive
      // with their directory and tags intact.
      final unrelatedIds = <String>[];
      for (var index = 0; index < 10000 && unrelatedIds.length < 12; index++) {
        final candidate = 'unrelated-$index';
        if (mediaCollectionIdFromMediaId(candidate) < 0) {
          unrelatedIds.add(candidate);
        }
      }
      expect(unrelatedIds, hasLength(12));
      await isar.writeTxn(() async {
        await isar.collection<DirectoryCollection>().putAll(
          <DirectoryCollection>[
            DirectoryModel(
              id: 'dir-legacy',
              path: '/lib/legacy',
              name: 'Legacy',
              profileIds: const <String>[_profile],
              lastModified: DateTime.utc(2024, 1, 1),
            ).toCollection(),
            DirectoryModel(
              id: 'dir-stable',
              path: '/lib/stable',
              name: 'Stable',
              profileIds: const <String>[_profile],
              lastModified: DateTime.utc(2024, 1, 1),
            ).toCollection(),
            DirectoryModel(
              id: 'dir-other',
              path: '/lib/other',
              name: 'Other',
              profileIds: const <String>[_profile],
              lastModified: DateTime.utc(2024, 1, 1),
            ).toCollection(),
          ],
        );
        await isar.collection<TagCollection>().put(
          TagModel(
            id: 't-keep',
            profileId: _profile,
            name: 't-keep',
            color: 0xFF000000,
            createdAt: DateTime.utc(2024, 1, 1),
          ).toCollection(),
        );
        await isar.collection<MediaCollection>().putAll(<MediaCollection>[
          for (var index = 0; index < legacyCount; index += 1)
            MediaModel(
              id: 'legacy-$index',
              path: '/lib/legacy/legacy-$index',
              name: 'legacy-$index.jpg',
              type: MediaType.image,
              size: index,
              lastModified: DateTime.utc(2024, 1, 1),
              tagIds: const <String>[],
              directoryId: 'dir-legacy',
            ).toCollection(),
          for (final id in unrelatedIds)
            MediaModel(
              id: id,
              path: '/lib/other/$id',
              name: '$id.jpg',
              type: MediaType.image,
              size: 7,
              lastModified: DateTime.utc(2024, 1, 1),
              tagIds: const <String>['t-keep'],
              directoryId: 'dir-other',
            ).toCollection(),
        ]);
      });

      final counting = _CountingIsarMediaStore(database);
      final dataSource = IsarMediaDataSource(
        database,
        profileId: _profile,
        mediaStoreBuilder: (_) => counting,
      );
      await dataSource.migrateDirectoryId('dir-legacy', 'dir-stable');

      // Every target moved ...
      expect(await counting.getByDirectoryId('dir-legacy'), isEmpty);
      expect(await counting.countByDirectoryId('dir-stable'), legacyCount);
      final moved = await counting.getByMediaId('legacy-0');
      expect(moved!.directoryId, 'dir-stable');
      final movedLast = await counting.getByMediaId(
        'legacy-${legacyCount - 1}',
      );
      expect(movedLast!.directoryId, 'dir-stable');
      // ... unrelated signed rows and their tags survived verbatim.
      for (final id in unrelatedIds) {
        final row = await counting.getByMediaId(id);
        expect(row, isNotNull);
        expect(row!.directoryId, 'dir-other');
        expect(row.tagIds, <String>['t-keep']);
      }
      // Each native migration batch drained at most 256 rows.
      expect(counting.fetchLimits, isNotEmpty);
      expect(counting.fetchLimits.every((limit) => limit <= 256), isTrue);
      expect(counting.putAllSizes, isNotEmpty);
      expect(counting.putAllSizes.every((size) => size <= 256), isTrue);
      expect(counting.putCount, 0);
      unawaited(database.close());
    }, skip: nativeSkip);
  });
}

/// Counting native store: still `is IsarMediaCollectionStore`, so the data
/// source takes the native bulk path against real Isar while the test
/// observes every migration batch size.
class _CountingIsarMediaStore extends IsarMediaCollectionStore {
  _CountingIsarMediaStore(super.database);

  final List<int> fetchLimits = <int>[];
  final List<int> putAllSizes = <int>[];
  int putCount = 0;

  @override
  Future<List<MediaCollection>> fetchFirstByDirectoryId(
    String directoryId, {
    required int limit,
  }) {
    fetchLimits.add(limit);
    return super.fetchFirstByDirectoryId(directoryId, limit: limit);
  }

  @override
  Future<void> putAll(List<MediaCollection> media) {
    putAllSizes.add(media.length);
    return super.putAll(media);
  }

  @override
  Future<void> put(MediaCollection media) {
    putCount += 1;
    return super.put(media);
  }
}

/// Locates a native Isar core library: the Flutter ephemeral symlink first
/// (the layout every other native test in this repo probes), then the
/// pub-cache copy so the tests run on checkouts without a macOS build.
String? _nativeIsarCorePath() {
  const String symlink =
      'macos/Flutter/ephemeral/.symlinks/plugins/'
      'isar_flutter_libs/macos/libisar.dylib';
  final File linked = File(symlink);
  if (linked.existsSync()) {
    return linked.absolute.path;
  }
  final String? pubCache = Platform.environment['PUB_CACHE'];
  final String home = Platform.environment['HOME'] ?? '';
  final List<String> roots = <String>[
    if (pubCache != null && pubCache.isNotEmpty) '$pubCache/hosted/pub.dev',
    if (home.isNotEmpty) '$home/.pub-cache/hosted/pub.dev',
  ];
  final List<File> found = <File>[];
  for (final String root in roots) {
    final Directory hosted = Directory(root);
    if (!hosted.existsSync()) {
      continue;
    }
    for (final FileSystemEntity entity in hosted.listSync()) {
      if (entity is! Directory) {
        continue;
      }
      if (!p.basename(entity.path).startsWith('isar_flutter_libs-')) {
        continue;
      }
      final File candidate = File('${entity.path}/macos/libisar.dylib');
      if (candidate.existsSync()) {
        found.add(candidate);
      }
    }
  }
  if (found.isEmpty) {
    return null;
  }
  found.sort((File a, File b) => a.path.compareTo(b.path));
  return found.last.path;
}
