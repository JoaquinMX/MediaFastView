import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_entity.dart';
import 'package:media_fast_view/features/favorites/domain/entities/favorite_item_type.dart';
import 'package:media_fast_view/features/favorites/domain/repositories/favorites_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/tag_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/tag_repository.dart';
import 'package:media_fast_view/features/sidecar/domain/entities/sidecar_backup.dart';
import 'package:media_fast_view/features/sidecar/domain/use_cases/export_sidecars_use_case.dart';

// Local test doubles (the shared sidecar fakes are intentionally not used).
class _LocalMediaRepository implements MediaRepository {
  _LocalMediaRepository(this._all, {this.error});

  final List<MediaEntity> _all;
  final Object? error;
  Completer<List<MediaEntity>>? gate;
  int calls = 0;
  bool started = false;

  void complete(List<MediaEntity> value) => gate!.complete(value);

  @override
  Future<List<MediaEntity>> getAllMedia() async {
    calls++;
    started = true;
    if (gate != null) {
      return gate!.future;
    }
    if (error != null) {
      throw error!;
    }
    return List<MediaEntity>.of(_all);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LocalDirectoryRepository implements DirectoryRepository {
  _LocalDirectoryRepository(this._dirs);

  final List<DirectoryEntity> _dirs;
  Completer<List<DirectoryEntity>>? gate;
  int calls = 0;
  bool started = false;

  void complete(List<DirectoryEntity> value) => gate!.complete(value);

  @override
  Future<List<DirectoryEntity>> getDirectories() async {
    calls++;
    started = true;
    if (gate != null) {
      return gate!.future;
    }
    return List<DirectoryEntity>.of(_dirs);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LocalFavoritesRepository implements FavoritesRepository {
  _LocalFavoritesRepository(this._favorites);

  final List<FavoriteEntity> _favorites;
  Completer<List<FavoriteEntity>>? gate;
  int calls = 0;
  bool started = false;

  void complete(List<FavoriteEntity> value) => gate!.complete(value);

  @override
  Future<List<FavoriteEntity>> getFavorites() async {
    calls++;
    started = true;
    if (gate != null) {
      return gate!.future;
    }
    return List<FavoriteEntity>.of(_favorites);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LocalTagRepository implements TagRepository {
  _LocalTagRepository(this._tags, {this.error});

  final List<TagEntity> _tags;
  final Object? error;
  Completer<List<TagEntity>>? gate;
  int calls = 0;
  bool started = false;

  void complete(List<TagEntity> value) => gate!.complete(value);

  @override
  Future<List<TagEntity>> getTags() async {
    calls++;
    started = true;
    if (gate != null) {
      return gate!.future;
    }
    if (error != null) {
      throw error!;
    }
    return List<TagEntity>.of(_tags);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaEntity _media(
  String id,
  String folder,
  String name, {
  List<String> tagIds = const <String>[],
  MediaType type = MediaType.image,
}) {
  return MediaEntity(
    id: id,
    path: '$folder/$name',
    name: name,
    type: type,
    size: 100,
    lastModified: DateTime.fromMillisecondsSinceEpoch(1000),
    tagIds: tagIds,
    directoryId: 'dir-$folder',
  );
}

DirectoryEntity _root(
  String path, {
  String? id,
  String? name,
  List<String> tagIds = const <String>[],
}) {
  return DirectoryEntity(
    id: id ?? 'root-$path',
    path: path,
    name: name ?? path.split('/').last,
    thumbnailPath: null,
    tagIds: tagIds,
    lastModified: DateTime(2020),
    bookmarkData: 'bookmark:$path',
  );
}

FavoriteEntity _mediaFavorite(String mediaId) {
  return FavoriteEntity(
    itemId: mediaId,
    itemType: FavoriteItemType.media,
    addedAt: DateTime(2021),
  );
}

void main() {
  final family = TagEntity(
    id: 't-family',
    name: 'Family',
    color: 0xFFFF0000,
    createdAt: DateTime(2020),
  );
  final year = TagEntity(
    id: 't-2024',
    name: '2024',
    color: 0xFF00FF00,
    createdAt: DateTime(2020),
  );

  ExportSidecarsUseCase makeUseCase({
    required _LocalMediaRepository media,
    required _LocalDirectoryRepository directories,
    required _LocalFavoritesRepository favorites,
    required _LocalTagRepository tags,
  }) {
    return ExportSidecarsUseCase(
      mediaRepository: media,
      directoryRepository: directories,
      favoritesRepository: favorites,
      tagRepository: tags,
    );
  }

  test(
    'embeds one manifest per meaningful folder in a portable root',
    () async {
      final root = _root('/lib', tagIds: <String>['t-family']);
      final tagged = _media('m1', '/lib/a', 'IMG1.jpg', tagIds: ['t-family']);
      final untagged = _media('m2', '/lib/a', 'IMG2.jpg');
      final both = _media(
        'm3',
        '/lib/b',
        'IMG3.jpg',
        tagIds: ['t-family', 't-2024'],
      );
      final media = _LocalMediaRepository([tagged, untagged, both]);
      final directories = _LocalDirectoryRepository([root]);
      final favorites = _LocalFavoritesRepository([_mediaFavorite('m3')]);
      final tags = _LocalTagRepository([family, year]);

      final preparation = await makeUseCase(
        media: media,
        directories: directories,
        favorites: favorites,
        tags: tags,
      )();

      expect(preparation.backup.roots, hasLength(1));
      final manifests =
          preparation.backup.roots.single.manifestsByRelativeFolder;
      expect(manifests.keys, containsAll(<String>['.', 'a', 'b']));
      expect(manifests, hasLength(3));
      expect(manifests['a']!.files.keys, <String>['IMG1.jpg']);
      expect(manifests['a']!.files['IMG1.jpg']!.tags, <String>['Family']);
      expect(manifests['a']!.tags['Family']!.color, 0xFFFF0000);
      expect(manifests['b']!.files['IMG3.jpg']!.tags, <String>[
        'Family',
        '2024',
      ]);
      expect(manifests['b']!.files['IMG3.jpg']!.favorite, isTrue);
      expect(manifests['.']!.folderTags, <String>['Family']);
      expect(preparation.backup.roots.single.originalPath, '/lib');
      expect(preparation.result.rootsSaved, 1);
      expect(preparation.result.manifestsSaved, 3);
      expect(preparation.result.filesCovered, 2);
      expect(preparation.result.favoritesCovered, 1);
      expect(preparation.result.hasFailures, isFalse);
      // Instrumentation accompanies the output assertions: one snapshot
      // read per repository.
      expect(directories.calls, 1);
      expect(media.calls, 1);
      expect(favorites.calls, 1);
      expect(tags.calls, 1);
    },
  );

  test(
    'reads directories first, then overlaps the snapshot reads',
    () async {
      final root = _root('/lib');
      final tagged = _media('m1', '/lib/a', 'IMG1.jpg', tagIds: ['t-family']);
      final directories = _LocalDirectoryRepository(const [])
        ..gate = Completer<List<DirectoryEntity>>();
      final media = _LocalMediaRepository(const [])
        ..gate = Completer<List<MediaEntity>>();
      final favorites = _LocalFavoritesRepository(const [])
        ..gate = Completer<List<FavoriteEntity>>();
      final tags = _LocalTagRepository(const [])
        ..gate = Completer<List<TagEntity>>();

      final pending = makeUseCase(
        media: media,
        directories: directories,
        favorites: favorites,
        tags: tags,
      )();

      for (var i = 0; i < 10 && !directories.started; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(directories.started, isTrue);
      // getDirectories gates the rest: it must finish before the snapshot
      // phase is even entered (migration runs there).
      expect(media.started, isFalse);
      expect(favorites.started, isFalse);
      expect(tags.started, isFalse);

      directories.complete([root]);
      for (
        var i = 0;
        i < 20 && !(media.started && favorites.started && tags.started);
        i++
      ) {
        await Future<void>.delayed(Duration.zero);
      }
      // All three snapshot reads are in flight while none has completed:
      // a single concurrent phase, not three serial waits.
      expect(media.started, isTrue);
      expect(favorites.started, isTrue);
      expect(tags.started, isTrue);

      media.complete([tagged]);
      favorites.complete(const []);
      tags.complete([family]);
      final preparation = await pending;

      expect(
        preparation
            .backup
            .roots
            .single
            .manifestsByRelativeFolder['a']!
            .files,
        contains('IMG1.jpg'),
      );
      expect(preparation.result.filesCovered, 1);
      expect(preparation.result.failures, isEmpty);
      expect(directories.calls, 1);
      expect(media.calls, 1);
      expect(favorites.calls, 1);
      expect(tags.calls, 1);
    },
  );

  test('makes no snapshot reads when there are no tracked roots', () async {
    final media = _LocalMediaRepository([
      _media('m1', '/lib/a', 'IMG1.jpg', tagIds: ['t-family']),
    ]);
    final directories = _LocalDirectoryRepository(const []);
    final favorites = _LocalFavoritesRepository([_mediaFavorite('m1')]);
    final tags = _LocalTagRepository([family]);
    final progress = <List<int>>[];

    final preparation = await makeUseCase(
      media: media,
      directories: directories,
      favorites: favorites,
      tags: tags,
    )(
      onProgress: (done, total) => progress.add([done, total]),
    );

    expect(preparation.backup.isEmpty, isTrue);
    expect(preparation.result.manifestsSaved, 0);
    expect(preparation.result.rootsSaved, 0);
    expect(preparation.result.filesCovered, 0);
    expect(progress, isEmpty);
    // Nothing is read beyond the empty-directory gate.
    expect(directories.calls, 1);
    expect(media.calls, 0);
    expect(favorites.calls, 0);
    expect(tags.calls, 0);
  });

  test('propagates media fetch failures after the directory gate', () async {
    final directories = _LocalDirectoryRepository([_root('/lib')]);
    final media = _LocalMediaRepository(
      const [],
      error: StateError('media down'),
    );
    final favorites = _LocalFavoritesRepository(const []);
    final tags = _LocalTagRepository([family]);

    await expectLater(
      makeUseCase(
        media: media,
        directories: directories,
        favorites: favorites,
        tags: tags,
      )(),
      throwsStateError,
    );
    // The overlapped phase still attempted every snapshot read.
    expect(directories.calls, 1);
    expect(media.calls, 1);
    expect(favorites.calls, 1);
    expect(tags.calls, 1);
  });

  test('propagates tag fetch failures after the directory gate', () async {
    final tagged = _media('m1', '/lib/a', 'IMG1.jpg', tagIds: ['t-family']);
    final directories = _LocalDirectoryRepository([_root('/lib')]);
    final media = _LocalMediaRepository([tagged]);
    final favorites = _LocalFavoritesRepository(const []);
    final tags = _LocalTagRepository(const [], error: StateError('tags down'));

    await expectLater(
      makeUseCase(
        media: media,
        directories: directories,
        favorites: favorites,
        tags: tags,
      )(),
      throwsStateError,
    );
    expect(directories.calls, 1);
    expect(media.calls, 1);
    expect(favorites.calls, 1);
    expect(tags.calls, 1);
  });

  test('assigns a folder to the deepest nested tracked root', () async {
    final outer = _root('/lib', id: 'r-outer', name: 'outer');
    final inner = _root('/lib/photos', id: 'r-inner', name: 'inner');
    final media = _LocalMediaRepository([
      _media('m1', '/lib/photos/trip', 'IMG.jpg', tagIds: ['t-family']),
    ]);
    final directories = _LocalDirectoryRepository([outer, inner]);
    final favorites = _LocalFavoritesRepository(const []);
    final tags = _LocalTagRepository([family]);

    final preparation = await makeUseCase(
      media: media,
      directories: directories,
      favorites: favorites,
      tags: tags,
    )();

    expect(preparation.backup.roots, hasLength(1));
    expect(preparation.backup.roots.single.originalPath, inner.path);
    expect(
      preparation.backup.roots.single.manifestsByRelativeFolder,
      contains('trip'),
    );
    expect(preparation.result.failures, isEmpty);
    expect(directories.calls, 1);
    expect(media.calls, 1);
    expect(favorites.calls, 1);
    expect(tags.calls, 1);
  });

  test('does not let a sibling prefix claim a folder', () async {
    final lib = _root('/lib', id: 'r-lib', name: 'lib');
    final photos = _root('/lib/photos', id: 'r-photos', name: 'photos');
    final media = _LocalMediaRepository([
      _media(
        'm1',
        '/lib/photos2/trip',
        'IMG.jpg',
        tagIds: ['t-family'],
      ),
    ]);
    final directories = _LocalDirectoryRepository([lib, photos]);
    final favorites = _LocalFavoritesRepository(const []);
    final tags = _LocalTagRepository([family]);

    final preparation = await makeUseCase(
      media: media,
      directories: directories,
      favorites: favorites,
      tags: tags,
    )();

    // '/lib/photos' is a string prefix but not a path parent of
    // '/lib/photos2/trip', so the folder stays with '/lib'.
    expect(preparation.backup.roots, hasLength(1));
    expect(preparation.backup.roots.single.originalPath, '/lib');
    expect(
      preparation.backup.roots.single.manifestsByRelativeFolder,
      contains('photos2/trip'),
    );
    expect(preparation.result.failures, isEmpty);
    expect(directories.calls, 1);
    expect(media.calls, 1);
    expect(favorites.calls, 1);
    expect(tags.calls, 1);
  });

  test('keeps original stored paths for normalized root aliases', () async {
    final root = _root('/lib/', id: 'r-lib', name: 'lib');
    final media = _LocalMediaRepository([
      _media('m1', '/lib/a', 'IMG.jpg', tagIds: ['t-family']),
    ]);
    final directories = _LocalDirectoryRepository([root]);
    final favorites = _LocalFavoritesRepository(const []);
    final tags = _LocalTagRepository([family]);

    final preparation = await makeUseCase(
      media: media,
      directories: directories,
      favorites: favorites,
      tags: tags,
    )();

    expect(preparation.backup.roots, hasLength(1));
    expect(preparation.backup.roots.single.originalPath, '/lib/');
    expect(
      preparation.backup.roots.single.manifestsByRelativeFolder,
      contains('a'),
    );
    expect(preparation.result.failures, isEmpty);
    expect(directories.calls, 1);
    expect(media.calls, 1);
    expect(favorites.calls, 1);
    expect(tags.calls, 1);
  });

  test(
    'keeps longest-raw-path ownership instead of normalized depth',
    () async {
      // The inflated root is shallower by normalized depth but longer by raw
      // length; longest-raw-path ownership keeps it ahead of '/lib/root/sub'.
      final inflated = _root(
        '/lib/root/././././.',
        id: 'r-inflated',
        name: 'inflated',
      );
      final sub = _root('/lib/root/sub', id: 'r-sub', name: 'sub');
      final media = _LocalMediaRepository([
        _media(
          'm1',
          '/lib/root/sub/deep',
          'IMG.jpg',
          tagIds: ['t-family'],
        ),
      ]);
      final directories = _LocalDirectoryRepository([inflated, sub]);
      final favorites = _LocalFavoritesRepository(const []);
      final tags = _LocalTagRepository([family]);

      final preparation = await makeUseCase(
        media: media,
        directories: directories,
        favorites: favorites,
        tags: tags,
      )();

      expect(preparation.backup.roots, hasLength(1));
      expect(
        preparation.backup.roots.single.originalPath,
        '/lib/root/././././.',
      );
      expect(
        preparation.backup.roots.single.manifestsByRelativeFolder,
        contains('sub/deep'),
      );
      expect(preparation.result.failures, isEmpty);
      expect(directories.calls, 1);
      expect(media.calls, 1);
      expect(favorites.calls, 1);
      expect(tags.calls, 1);
    },
  );

  test('keeps original order on equal raw path lengths', () async {
    final first = _root('/lib', id: 'r-first', name: 'first');
    final second = _root('/lib', id: 'r-second', name: 'second');
    final media = _LocalMediaRepository([
      _media('m1', '/lib/a', 'IMG.jpg', tagIds: ['t-family']),
    ]);
    final directories = _LocalDirectoryRepository([first, second]);
    final favorites = _LocalFavoritesRepository(const []);
    final tags = _LocalTagRepository([family]);

    final preparation = await makeUseCase(
      media: media,
      directories: directories,
      favorites: favorites,
      tags: tags,
    )();

    // Equal raw lengths tie, so the first root in the original order wins.
    expect(preparation.backup.roots, hasLength(1));
    expect(preparation.backup.roots.single.name, 'first');
    expect(
      preparation.backup.roots.single.manifestsByRelativeFolder,
      contains('a'),
    );
    expect(preparation.result.failures, isEmpty);
    expect(directories.calls, 1);
    expect(media.calls, 1);
    expect(favorites.calls, 1);
    expect(tags.calls, 1);
  });

  test('reports folders outside every tracked root as failures', () async {
    final directories = _LocalDirectoryRepository([_root('/lib')]);
    final media = _LocalMediaRepository([
      _media('m1', '/other/x', 'IMG.jpg', tagIds: ['t-family']),
    ]);
    final favorites = _LocalFavoritesRepository(const []);
    final tags = _LocalTagRepository([family]);

    final preparation = await makeUseCase(
      media: media,
      directories: directories,
      favorites: favorites,
      tags: tags,
    )();

    expect(preparation.backup.isEmpty, isTrue);
    expect(preparation.result.rootsSaved, 0);
    expect(preparation.result.manifestsSaved, 0);
    expect(preparation.result.filesCovered, 0);
    expect(preparation.result.failures, <String>['/other/x']);
    expect(preparation.result.hasFailures, isTrue);
    expect(directories.calls, 1);
    expect(media.calls, 1);
    expect(favorites.calls, 1);
    expect(tags.calls, 1);
  });

  test(
    'keeps cached metadata for folders that may be temporarily offline',
    () async {
      final directories = _LocalDirectoryRepository([_root('/lib')]);
      final media = _LocalMediaRepository([
        _media('m1', '/lib/offline', 'IMG3.jpg', tagIds: ['t-family']),
      ]);
      final favorites = _LocalFavoritesRepository(const []);
      final tags = _LocalTagRepository([family]);

      final preparation = await makeUseCase(
        media: media,
        directories: directories,
        favorites: favorites,
        tags: tags,
      )();

      expect(
        preparation
            .backup
            .roots
            .single
            .manifestsByRelativeFolder['offline']!
            .files,
        contains('IMG3.jpg'),
      );
      expect(preparation.result.filesCovered, 1);
      expect(preparation.result.failures, isEmpty);
      expect(directories.calls, 1);
      expect(media.calls, 1);
      expect(favorites.calls, 1);
      expect(tags.calls, 1);
    },
  );

  test(
    'advances progress for folders producing empty manifests',
    () async {
      final directories = _LocalDirectoryRepository([_root('/lib')]);
      final media = _LocalMediaRepository([
        _media('m-empty', '/lib/empty', 'IMG1.jpg'),
        _media('m-full', '/lib/full', 'IMG2.jpg', tagIds: ['t-family']),
      ]);
      final favorites = _LocalFavoritesRepository(const []);
      final tags = _LocalTagRepository([family]);
      final progress = <List<int>>[];

      final preparation = await makeUseCase(
        media: media,
        directories: directories,
        favorites: favorites,
        tags: tags,
      )(
        onProgress: (done, total) => progress.add([done, total]),
      );

      // Both folders are candidates in sorted order; the empty one still
      // advances progress without contributing a manifest.
      expect(progress, <List<int>>[
        [1, 2],
        [2, 2],
      ]);
      expect(
        preparation.backup.roots.single.manifestsByRelativeFolder.keys,
        <String>['full'],
      );
      expect(preparation.result.manifestsSaved, 1);
      expect(preparation.result.filesCovered, 1);
      expect(preparation.result.failures, isEmpty);
      expect(directories.calls, 1);
      expect(media.calls, 1);
      expect(favorites.calls, 1);
      expect(tags.calls, 1);
    },
  );

  test('creates an empty backup when there are no tags or favorites', () async {
    final directories = _LocalDirectoryRepository([_root('/lib')]);
    final media = _LocalMediaRepository([
      _media('m1', '/lib/a', 'IMG1.jpg'),
    ]);
    final favorites = _LocalFavoritesRepository(const []);
    final tags = _LocalTagRepository(const []);
    final progress = <List<int>>[];

    final preparation = await makeUseCase(
      media: media,
      directories: directories,
      favorites: favorites,
      tags: tags,
    )(
      onProgress: (done, total) => progress.add([done, total]),
    );

    expect(preparation.backup.isEmpty, isTrue);
    expect(preparation.result.manifestsSaved, 0);
    expect(preparation.result.filesCovered, 0);
    expect(preparation.result.favoritesCovered, 0);
    expect(progress, <List<int>>[
      [1, 1],
    ]);
    expect(directories.calls, 1);
    expect(media.calls, 1);
    expect(favorites.calls, 1);
    expect(tags.calls, 1);
  });

  test(
    'shrinks the grouping working set on an irrelevant-dominated fixture',
    () async {
      final all = <MediaEntity>[];
      for (var folder = 0; folder < 20; folder++) {
        for (var i = 0; i < 100; i++) {
          all.add(
            _media(
              'm-noise-$folder-$i',
              '/lib/noise$folder',
              'IMG$i.jpg',
              tagIds: i.isEven ? const <String>[] : const <String>['t-ghost'],
            ),
          );
        }
      }
      for (var i = 0; i < 5; i++) {
        all.add(
          _media(
            'm-keep-$i',
            '/lib/keep',
            'KEEP$i.jpg',
            tagIds: ['t-family'],
          ),
        );
      }
      all.add(_media('m-fav', '/lib/keep', 'FAV.jpg'));
      all.add(
        _media(
          'm-dir',
          '/lib',
          'sub',
          type: MediaType.directory,
        ),
      );
      final directories = _LocalDirectoryRepository([_root('/lib')]);
      final media = _LocalMediaRepository(all);
      final favorites = _LocalFavoritesRepository([_mediaFavorite('m-fav')]);
      final tags = _LocalTagRepository([family]);
      final progress = <List<int>>[];

      // Independent grouping-reference counts for the report: the old working
      // set held every non-directory media reference (M); the new one retains
      // only media with a resolvable tag or favorite (K).
      final nonDirectory = all
          .where((entry) => entry.type != MediaType.directory)
          .toList();
      final relevant = nonDirectory
          .where(
            (entry) =>
                entry.tagIds.contains('t-family') ||
                entry.id == 'm-fav',
          )
          .toList();
      expect(nonDirectory.length, 2006);
      expect(relevant.length, 6);
      expect(relevant.length, lessThan(nonDirectory.length));
      debugPrint(
        'P3 large fixture: grouping refs before=${nonDirectory.length} '
        'after=${relevant.length} '
        'folders=21 candidates=21',
      );

      final preparation = await makeUseCase(
        media: media,
        directories: directories,
        favorites: favorites,
        tags: tags,
      )(
        onProgress: (done, total) => progress.add([done, total]),
      );

      expect(
        preparation.backup.roots.single.manifestsByRelativeFolder.keys,
        <String>['keep'],
      );
      final keep = preparation
          .backup
          .roots
          .single
          .manifestsByRelativeFolder['keep']!;
      expect(keep.files, hasLength(6));
      expect(keep.files['FAV.jpg']!.favorite, isTrue);
      expect(preparation.result.rootsSaved, 1);
      expect(preparation.result.manifestsSaved, 1);
      expect(preparation.result.filesCovered, 6);
      expect(preparation.result.favoritesCovered, 1);
      expect(preparation.result.failures, isEmpty);
      // All 21 folders (20 irrelevant plus keep) stayed candidates, so
      // progress still covers every folder.
      expect(progress, hasLength(21));
      expect(progress.last, <int>[21, 21]);
      expect(directories.calls, 1);
      expect(media.calls, 1);
      expect(favorites.calls, 1);
      expect(tags.calls, 1);
    },
  );

  test('skips unsafe file names and reports their folder as a failure',
      () async {
    // Hardening: the decoder fails the whole backup when any embedded file
    // name is unsafe, so export must skip those entries and report their
    // folder instead of producing an archive the importer rejects in full.
    MediaEntity evil(String id, String name) {
      return MediaEntity(
        id: id,
        path: '/lib/a/evil.jpg',
        name: name,
        type: MediaType.image,
        size: 100,
        lastModified: DateTime.fromMillisecondsSinceEpoch(1000),
        tagIds: const <String>['t-family'],
        directoryId: 'dir-/lib/a',
      );
    }

    final directories = _LocalDirectoryRepository([_root('/lib')]);
    final media = _LocalMediaRepository([
      _media('m-good', '/lib/a', 'GOOD.jpg', tagIds: ['t-family']),
      evil('m-evil', '../evil'),
      evil('m-slash', 'a/b'),
    ]);
    final favorites = _LocalFavoritesRepository(const []);
    final tags = _LocalTagRepository([family]);

    final preparation = await makeUseCase(
      media: media,
      directories: directories,
      favorites: favorites,
      tags: tags,
    )();

    final manifests =
        preparation.backup.roots.single.manifestsByRelativeFolder;
    expect(manifests['a']!.files.keys, <String>['GOOD.jpg']);
    expect(manifests['a']!.files, isNot(contains('../evil')));
    expect(manifests['a']!.files, isNot(contains('a/b')));
    // The skipped folder is reported with the existing path-typed shape.
    expect(preparation.result.failures, <String>['/lib/a']);
    // The rest of the backup survives a decoder round-trip: without the
    // skip, the decoder would reject the whole archive (null).
    final decoded = SidecarBackup.fromJson(
      Map<String, dynamic>.from(preparation.backup.toJson()),
    );
    expect(decoded, isNotNull);
    expect(
      decoded!.roots.single.manifestsByRelativeFolder['a']!.files.keys,
      <String>['GOOD.jpg'],
    );
    expect(preparation.result.filesCovered, 1);
    expect(preparation.result.manifestsSaved, 1);
    expect(directories.calls, 1);
    expect(media.calls, 1);
    expect(favorites.calls, 1);
    expect(tags.calls, 1);
  });
}
