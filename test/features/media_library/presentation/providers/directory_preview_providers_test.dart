import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/services/file_service.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_cover_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_cover_repository.dart';
import 'package:media_fast_view/features/media_library/presentation/models/directory_preview.dart';
import 'package:media_fast_view/features/media_library/presentation/providers/directory_cover_controller.dart';
import 'package:media_fast_view/features/media_library/presentation/providers/directory_preview_catalog_invalidator.dart';
import 'package:media_fast_view/features/media_library/presentation/providers/directory_preview_providers.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_disk_cache.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/media_mutation_bus.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';

class _FakeFileService extends FileService {
  _FakeFileService(
    this.contentsByPath, {
    this.failPaths = const <String>{},
    this.onFileStat,
  });

  final Map<String, List<FileSystemEntity>> contentsByPath;
  final Set<String> failPaths;
  final void Function(String filePath)? onFileStat;
  final Map<String, int> _readCounts = <String, int>{};

  int readCountForPath(String path) => _readCounts[path] ?? 0;

  @override
  Future<List<FileSystemEntity>> getDirectoryContents(
    String directoryPath,
  ) async {
    _readCounts[directoryPath] = (_readCounts[directoryPath] ?? 0) + 1;
    if (failPaths.contains(directoryPath)) {
      throw const FileSystemException('Cannot scan directory');
    }
    return contentsByPath[directoryPath] ?? <FileSystemEntity>[];
  }

  @override
  Future<FileStat> getFileStat(String filePath) async {
    onFileStat?.call(filePath);
    return File(filePath).stat();
  }
}

class _BlockingFileService extends FileService {
  _BlockingFileService(this.contentsByPath, this.gate, this.onScanDelta);

  final Map<String, List<FileSystemEntity>> contentsByPath;
  final Future<void> gate;
  final void Function(int delta) onScanDelta;

  @override
  Future<List<FileSystemEntity>> getDirectoryContents(
    String directoryPath,
  ) async {
    onScanDelta(1);
    try {
      await gate;
    } finally {
      onScanDelta(-1);
    }
    return contentsByPath[directoryPath] ?? <FileSystemEntity>[];
  }

  @override
  Future<FileStat> getFileStat(String filePath) async {
    return File(filePath).stat();
  }
}

class _GatedFileService extends FileService {
  _GatedFileService(this.contentsByPath, this.scanFuture, {this.onFileStat});

  final Map<String, List<FileSystemEntity>> contentsByPath;
  final Future<List<FileSystemEntity>> scanFuture;
  final void Function(String filePath)? onFileStat;

  /// Entries into the gated scan, so tests can wait for the in-flight
  /// build deterministically instead of sleeping a fixed window.
  int scanCalls = 0;

  @override
  Future<List<FileSystemEntity>> getDirectoryContents(
    String directoryPath,
  ) async {
    scanCalls++;
    return scanFuture;
  }

  @override
  Future<FileStat> getFileStat(String filePath) async {
    onFileStat?.call(filePath);
    return File(filePath).stat();
  }
}

class _FakeThumbnailDiskCache extends ThumbnailDiskCache {
  _FakeThumbnailDiskCache(
    this.thumbnailPaths, {
    this.throwPaths = const <String>{},
  });

  final Map<String, String> thumbnailPaths;
  final Set<String> throwPaths;
  final List<ThumbnailRequest> requests = <ThumbnailRequest>[];

  @override
  Future<File?> read(ThumbnailRequest request) async {
    requests.add(request);
    if (throwPaths.contains(request.path)) {
      throw const FileSystemException('Cache entry unavailable');
    }
    final thumbnailPath = thumbnailPaths[request.path];
    return thumbnailPath == null ? null : File(thumbnailPath);
  }
}

class _FakeDirectoryCoverRepository implements DirectoryCoverRepository {
  _FakeDirectoryCoverRepository([this.cover]);

  DirectoryCoverEntity? cover;

  @override
  Future<void> clearCovers() async => cover = null;

  @override
  Future<DirectoryCoverEntity?> getCover(String directoryPath) async {
    return cover?.directoryPath == directoryPath ? cover : null;
  }

  @override
  Future<void> rebaseDirectoryTree({
    required String oldRootPath,
    required String newRootPath,
  }) async {}

  @override
  Future<void> reconcileMediaMove({
    required String oldPath,
    required String newPath,
  }) async {}

  @override
  Future<void> removeCover(String directoryPath) async => cover = null;

  @override
  Future<void> removeCoverForSource(String sourcePath) async => cover = null;

  @override
  Future<void> removeCoversUnder(String directoryPath) async => cover = null;

  @override
  Future<void> saveCover(DirectoryCoverEntity cover) async {
    this.cover = cover;
  }
}

class _RecordingBookmarkAccess implements DirectoryPreviewBookmarkAccess {
  _RecordingBookmarkAccess(this.scopePath);

  final String scopePath;
  final List<String> startedBookmarks = <String>[];
  final List<String> stoppedBookmarks = <String>[];
  bool isAccessing = false;

  @override
  Future<String> startAccessingBookmark(String bookmarkData) async {
    startedBookmarks.add(bookmarkData);
    isAccessing = true;
    return scopePath;
  }

  @override
  Future<void> stopAccessingBookmark(String bookmarkData) async {
    stoppedBookmarks.add(bookmarkData);
    isAccessing = false;
  }
}

ProviderContainer _createContainer({
  required FileService fileService,
  required ThumbnailDiskCache thumbnailDiskCache,
  bool diskCacheEnabled = true,
  DirectoryCoverRepository? directoryCoverRepository,
  DirectoryPreviewBookmarkAccess? bookmarkAccess,
  String? inheritedBookmark,
}) {
  return ProviderContainer(
    overrides: <Override>[
      fileServiceProvider.overrideWithValue(fileService),
      thumbnailDiskCacheProvider.overrideWithValue(thumbnailDiskCache),
      thumbnailDiskCacheEnabledProvider.overrideWithValue(diskCacheEnabled),
      directoryCoverRepositoryProvider.overrideWithValue(
        directoryCoverRepository ?? _FakeDirectoryCoverRepository(),
      ),
      directoryPreviewInheritedBookmarkProvider.overrideWith(
        (ref, directoryPath) => inheritedBookmark,
      ),
      if (bookmarkAccess != null)
        directoryPreviewBookmarkAccessProvider.overrideWithValue(
          bookmarkAccess,
        ),
      activeProfileIdProvider.overrideWith(
        () => ActiveProfileIdNotifier('test-profile'),
      ),
    ],
  );
}

Future<File> _writeFile(Directory directory, String name) async {
  final file = File('${directory.path}/$name');
  await file.writeAsBytes(<int>[1, 2, 3]);
  return file;
}

DirectoryPreviewCatalogQuery _query(String directoryPath, {String? bookmark}) {
  return DirectoryPreviewCatalogQuery(
    directoryPath: directoryPath,
    bookmarkData: bookmark,
  );
}

MediaEntity _media(String path) {
  return MediaEntity(
    id: path,
    path: path,
    name: path.split('/').last,
    type: MediaType.image,
    size: 1,
    lastModified: DateTime(2025),
    tagIds: const <String>[],
    directoryId: 'directory',
  );
}

void main() {
  test('catalog queries have value equality for path and bookmark', () {
    expect(
      _query('/library/a', bookmark: 'scope'),
      _query('/library/a', bookmark: 'scope'),
    );
    expect(
      _query('/library/a', bookmark: 'scope').hashCode,
      _query('/library/a', bookmark: 'scope').hashCode,
    );
    expect(
      _query('/library/a'),
      isNot(_query('/library/a', bookmark: 'scope')),
    );
  });

  test(
    'orders custom, images, and cached videos and caps the catalog at five',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'media-fast-view-preview-order-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final custom = await _writeFile(directory, 'cover.mp4');
      final imageZ = await _writeFile(directory, 'z.jpg');
      final imageB = await _writeFile(directory, 'b.jpg');
      final imageA = await _writeFile(directory, 'a.png');
      final videoC = await _writeFile(directory, 'c.mp4');
      final videoD = await _writeFile(directory, 'd.mov');
      final cache = _FakeThumbnailDiskCache(<String, String>{
        videoC.path: '${directory.path}/c-cache.jpg',
        videoD.path: '${directory.path}/d-cache.jpg',
      });
      final container = _createContainer(
        fileService: _FakeFileService(<String, List<FileSystemEntity>>{
          directory.path: <FileSystemEntity>[
            imageZ,
            videoD,
            custom,
            imageB,
            videoC,
            imageA,
          ],
        }),
        thumbnailDiskCache: cache,
        directoryCoverRepository: _FakeDirectoryCoverRepository(
          DirectoryCoverEntity.media(
            directoryPath: directory.path,
            sourceFileName: 'cover.mp4',
            mediaType: MediaType.video,
            updatedAt: DateTime(2025),
          ),
        ),
      );
      addTearDown(container.dispose);

      final catalog = await container.read(
        directoryPreviewCatalogProvider(_query(directory.path)).future,
      );

      expect(catalog.previews, hasLength(5));
      expect(catalog.hasCustomCover, isTrue);
      expect(catalog.previews.first, isA<DirectoryCustomPreview>());
      expect(catalog.previews.map((preview) => preview.sourcePath), <String>[
        custom.path,
        imageA.path,
        imageB.path,
        imageZ.path,
        videoC.path,
      ]);
      expect(cache.requests.map((request) => request.path), <String>[
        videoC.path,
      ]);
      expect(cache.requests.single.thumbnailSize, ThumbnailSize.medium);
    },
  );

  test(
    'retains the smallest bounded image candidates in sorted order',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'media-fast-view-preview-candidate-bound-',
      );
      addTearDown(() => directory.delete(recursive: true));
      // Eight images presented largest-first: the catalog must order by
      // name, not retain scan order, and cap at five previews.
      const names = <String>[
        'h.jpg',
        'g.jpg',
        'f.jpg',
        'e.jpg',
        'd.jpg',
        'c.jpg',
        'b.jpg',
        'a.jpg',
      ];
      for (final name in names) {
        await _writeFile(directory, name);
      }
      final container = _createContainer(
        fileService: _FakeFileService(<String, List<FileSystemEntity>>{
          directory.path: <FileSystemEntity>[
            for (final name in names) File('${directory.path}/$name'),
          ],
        }),
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
      );
      addTearDown(container.dispose);

      final catalog = await container.read(
        directoryPreviewCatalogProvider(_query(directory.path)).future,
      );

      expect(catalog.previews, hasLength(5));
      expect(catalog.previews.map((preview) => preview.sourcePath), <String>[
        for (final name in <String>[
          'a.jpg',
          'b.jpg',
          'c.jpg',
          'd.jpg',
          'e.jpg',
        ])
          '${directory.path}/$name',
      ]);
    },
  );

  test(
    'single-preview and strip selects share the catalog ordering and count',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'media-fast-view-preview-derived-selects-',
      );
      addTearDown(() => directory.delete(recursive: true));
      for (final name in <String>['c.jpg', 'a.jpg', 'b.jpg']) {
        await _writeFile(directory, name);
      }
      final container = _createContainer(
        fileService: _FakeFileService(<String, List<FileSystemEntity>>{
          directory.path: <FileSystemEntity>[
            for (final name in <String>['c.jpg', 'a.jpg', 'b.jpg'])
              File('${directory.path}/$name'),
          ],
        }),
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
      );
      addTearDown(container.dispose);

      final catalog = await container.read(
        directoryPreviewCatalogProvider(_query(directory.path)).future,
      );
      final single = await container.read(
        directoryPreviewProvider(directory.path).future,
      );
      final strip = await container.read(
        directoryPreviewStripProvider(directory.path).future,
      );

      // The derived selects narrow the same catalog: identical primary,
      // identical ordered list, identical count.
      expect(catalog.previews, hasLength(3));
      expect(single?.sourcePath, catalog.primaryPreview?.sourcePath);
      expect(
        strip.previews.map((preview) => preview.sourcePath),
        catalog.previews.map((preview) => preview.sourcePath),
      );
      expect(strip.previews, hasLength(catalog.previews.length));
      expect(strip.hasStaleCustomCover, catalog.hasStaleCustomCover);
    },
  );

  test(
    'orders custom selections before automatic previews without duplicates',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'media-fast-view-preview-multi-custom-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final firstCustom = await _writeFile(directory, 'z-selected.jpg');
      final secondCustom = await _writeFile(directory, 'b-selected.jpg');
      final automaticA = await _writeFile(directory, 'a-automatic.jpg');
      final automaticC = await _writeFile(directory, 'c-automatic.jpg');
      final container = _createContainer(
        fileService: _FakeFileService(<String, List<FileSystemEntity>>{
          directory.path: <FileSystemEntity>[
            firstCustom,
            automaticC,
            secondCustom,
            automaticA,
          ],
        }),
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
        directoryCoverRepository: _FakeDirectoryCoverRepository(
          DirectoryCoverEntity.images(
            directoryPath: directory.path,
            sourceFileNames: <String>['z-selected.jpg', 'b-selected.jpg'],
            updatedAt: DateTime(2025),
          ),
        ),
      );
      addTearDown(container.dispose);

      final catalog = await container.read(
        directoryPreviewCatalogProvider(_query(directory.path)).future,
      );

      expect(catalog.customPreviews, hasLength(2));
      expect(catalog.previews.map((preview) => preview.sourcePath), <String>[
        firstCustom.path,
        secondCustom.path,
        automaticA.path,
        automaticC.path,
      ]);
      expect(
        catalog.previews
            .map((preview) => preview.sourcePath.toLowerCase())
            .toSet(),
        hasLength(catalog.previews.length),
      );
    },
  );

  test(
    'retains valid custom selections and reports only proven missing entries',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'media-fast-view-preview-partial-custom-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final firstCustom = await _writeFile(directory, 'one.jpg');
      final secondCustom = await _writeFile(directory, 'three.jpg');
      final automatic = await _writeFile(directory, 'automatic.jpg');
      final container = _createContainer(
        fileService: _FakeFileService(<String, List<FileSystemEntity>>{
          directory.path: <FileSystemEntity>[
            automatic,
            secondCustom,
            firstCustom,
          ],
        }),
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
        directoryCoverRepository: _FakeDirectoryCoverRepository(
          DirectoryCoverEntity.images(
            directoryPath: directory.path,
            sourceFileNames: <String>['one.jpg', 'missing.jpg', 'three.jpg'],
            updatedAt: DateTime(2025),
          ),
        ),
      );
      addTearDown(container.dispose);

      final catalog = await container.read(
        directoryPreviewCatalogProvider(_query(directory.path)).future,
      );

      expect(catalog.missingCustomCoverFileNames, <String>['missing.jpg']);
      expect(catalog.customPreviews, hasLength(2));
      expect(catalog.previews.map((preview) => preview.sourcePath), <String>[
        firstCustom.path,
        secondCustom.path,
        automatic.path,
      ]);
    },
  );

  test(
    'filters media-scan exclusions before ordering and video probing',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'media-fast-view-preview-exclusions-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final custom = await _writeFile(directory, 'cover.jpg');
      final customCompanion = await _writeFile(directory, '._cover.jpg');
      final image = await _writeFile(directory, 'image.jpg');
      final imageCompanion = await _writeFile(directory, '._image.jpg');
      final video = await _writeFile(directory, 'video.mp4');
      final videoCompanion = await _writeFile(directory, '._video.mp4');
      final statPaths = <String>[];
      final cache = _FakeThumbnailDiskCache(<String, String>{
        video.path: '${directory.path}/video-cache.jpg',
        videoCompanion.path: '${directory.path}/video-companion-cache.jpg',
      });
      final container = _createContainer(
        fileService: _FakeFileService(<String, List<FileSystemEntity>>{
          directory.path: <FileSystemEntity>[
            videoCompanion,
            imageCompanion,
            customCompanion,
            video,
            image,
            custom,
          ],
        }, onFileStat: statPaths.add),
        thumbnailDiskCache: cache,
        directoryCoverRepository: _FakeDirectoryCoverRepository(
          DirectoryCoverEntity.media(
            directoryPath: directory.path,
            sourceFileName: 'cover.jpg',
            mediaType: MediaType.image,
            updatedAt: DateTime(2025),
          ),
        ),
      );
      addTearDown(container.dispose);

      final catalog = await container.read(
        directoryPreviewCatalogProvider(_query(directory.path)).future,
      );

      expect(catalog.hasCustomCover, isTrue);
      expect(catalog.hasStaleCustomCover, isFalse);
      expect(catalog.previews.map((preview) => preview.sourcePath), <String>[
        custom.path,
        image.path,
        video.path,
      ]);
      expect(statPaths, <String>[custom.path, video.path]);
      expect(cache.requests.map((request) => request.path), <String>[
        video.path,
      ]);
    },
  );

  test(
    'treats a persisted excluded custom cover as stale after a scan',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'media-fast-view-preview-excluded-cover-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final excludedCover = await _writeFile(directory, '._cover.jpg');
      final automatic = await _writeFile(directory, 'photo.jpg');
      final container = _createContainer(
        fileService: _FakeFileService(<String, List<FileSystemEntity>>{
          directory.path: <FileSystemEntity>[excludedCover, automatic],
        }),
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
        directoryCoverRepository: _FakeDirectoryCoverRepository(
          DirectoryCoverEntity.media(
            directoryPath: directory.path,
            sourceFileName: '._cover.jpg',
            mediaType: MediaType.image,
            updatedAt: DateTime(2025),
          ),
        ),
      );
      addTearDown(container.dispose);

      final catalog = await container.read(
        directoryPreviewCatalogProvider(_query(directory.path)).future,
      );

      expect(catalog.hasCustomCover, isFalse);
      expect(catalog.hasStaleCustomCover, isTrue);
      expect(catalog.previews.map((preview) => preview.sourcePath), <String>[
        automatic.path,
      ]);
    },
  );

  test('no cover returns an empty catalog without scanning', () async {
    const directoryPath = '/tmp/no-cover-directory';
    final fileService = _FakeFileService(<String, List<FileSystemEntity>>{
      directoryPath: <FileSystemEntity>[File('$directoryPath/automatic.jpg')],
    });
    final container = _createContainer(
      fileService: fileService,
      thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
      directoryCoverRepository: _FakeDirectoryCoverRepository(
        DirectoryCoverEntity.none(
          directoryPath: directoryPath,
          updatedAt: DateTime(2025),
        ),
      ),
    );
    addTearDown(container.dispose);

    final catalog = await container.read(
      directoryPreviewCatalogProvider(_query(directoryPath)).future,
    );

    expect(catalog.isEmpty, isTrue);
    expect(fileService.readCountForPath(directoryPath), 0);
  });

  test(
    'only marks a missing custom cover stale after a successful scan',
    () async {
      const directoryPath = '/tmp/missing-custom-cover';
      final cover = DirectoryCoverEntity.media(
        directoryPath: directoryPath,
        sourceFileName: 'missing.jpg',
        mediaType: MediaType.image,
        updatedAt: DateTime(2025),
      );
      final successful = _createContainer(
        fileService: _FakeFileService(<String, List<FileSystemEntity>>{
          directoryPath: <FileSystemEntity>[
            File('$directoryPath/automatic.jpg'),
          ],
        }),
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
        directoryCoverRepository: _FakeDirectoryCoverRepository(cover),
      );
      addTearDown(successful.dispose);
      final failed = _createContainer(
        fileService: _FakeFileService(
          <String, List<FileSystemEntity>>{},
          failPaths: const <String>{directoryPath},
        ),
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
        directoryCoverRepository: _FakeDirectoryCoverRepository(cover),
      );
      addTearDown(failed.dispose);

      final availableCatalog = await successful.read(
        directoryPreviewCatalogProvider(_query(directoryPath)).future,
      );
      final unavailableCatalog = await failed.read(
        directoryPreviewCatalogProvider(_query(directoryPath)).future,
      );

      expect(availableCatalog.hasStaleCustomCover, isTrue);
      expect(availableCatalog.missingCustomCoverFileNames, <String>[
        'missing.jpg',
      ]);
      expect(availableCatalog.primaryPreview, isA<DirectoryImagePreview>());
      expect(unavailableCatalog.hasStaleCustomCover, isFalse);
      expect(unavailableCatalog.missingCustomCoverFileNames, isEmpty);
      expect(unavailableCatalog.isEmpty, isTrue);
    },
  );

  test('uses later cached videos after an isolated cache failure', () async {
    final directory = await Directory.systemTemp.createTemp(
      'media-fast-view-preview-video-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final first = await _writeFile(directory, 'a.mp4');
    final second = await _writeFile(directory, 'b.mov');
    final cache = _FakeThumbnailDiskCache(
      <String, String>{second.path: '${directory.path}/b-cache.jpg'},
      throwPaths: <String>{first.path},
    );
    final container = _createContainer(
      fileService: _FakeFileService(<String, List<FileSystemEntity>>{
        directory.path: <FileSystemEntity>[second, first],
      }),
      thumbnailDiskCache: cache,
    );
    addTearDown(container.dispose);

    final catalog = await container.read(
      directoryPreviewCatalogProvider(_query(directory.path)).future,
    );

    expect(catalog.previews, hasLength(1));
    expect(catalog.previews.single.sourcePath, second.path);
    expect(cache.requests.map((request) => request.path), <String>[
      first.path,
      second.path,
    ]);
  });

  test(
    'does not read automatic video cache entries when caching is disabled',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'media-fast-view-preview-cache-disabled-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final video = await _writeFile(directory, 'clip.mp4');
      final cache = _FakeThumbnailDiskCache(<String, String>{
        video.path: '${directory.path}/clip-cache.jpg',
      });
      final container = _createContainer(
        fileService: _FakeFileService(<String, List<FileSystemEntity>>{
          directory.path: <FileSystemEntity>[video],
        }),
        thumbnailDiskCache: cache,
        diskCacheEnabled: false,
      );
      addTearDown(container.dispose);

      final catalog = await container.read(
        directoryPreviewCatalogProvider(_query(directory.path)).future,
      );

      expect(catalog.isEmpty, isTrue);
      expect(cache.requests, isEmpty);
    },
  );

  test('keeps a custom video when caching is disabled', () async {
    final directory = await Directory.systemTemp.createTemp(
      'media-fast-view-preview-custom-video-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final video = await _writeFile(directory, 'chosen.mp4');
    final cache = _FakeThumbnailDiskCache(<String, String>{});
    final container = _createContainer(
      fileService: _FakeFileService(<String, List<FileSystemEntity>>{
        directory.path: <FileSystemEntity>[video],
      }),
      thumbnailDiskCache: cache,
      diskCacheEnabled: false,
      directoryCoverRepository: _FakeDirectoryCoverRepository(
        DirectoryCoverEntity.media(
          directoryPath: directory.path,
          sourceFileName: 'chosen.mp4',
          mediaType: MediaType.video,
          updatedAt: DateTime(2025),
        ),
      ),
    );
    addTearDown(container.dispose);

    final catalog = await container.read(
      directoryPreviewCatalogProvider(_query(directory.path)).future,
    );

    expect(catalog.primaryPreview, isA<DirectoryCustomPreview>());
    expect(
      (catalog.primaryPreview as DirectoryCustomPreview).media.type,
      MediaType.video,
    );
    expect(cache.requests, isEmpty);
  });

  test('refreshes a live catalog when the cache setting changes', () async {
    final directory = await Directory.systemTemp.createTemp(
      'media-fast-view-preview-setting-change-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final video = await _writeFile(directory, 'clip.mp4');
    final cache = _FakeThumbnailDiskCache(<String, String>{
      video.path: '${directory.path}/clip-cache.jpg',
    });
    final cacheEnabledProvider = StateProvider<bool>((ref) => true);
    final container = ProviderContainer(
      overrides: <Override>[
        fileServiceProvider.overrideWithValue(
          _FakeFileService(<String, List<FileSystemEntity>>{
            directory.path: <FileSystemEntity>[video],
          }),
        ),
        thumbnailDiskCacheProvider.overrideWithValue(cache),
        thumbnailDiskCacheEnabledProvider.overrideWith(
          (ref) => ref.watch(cacheEnabledProvider),
        ),
        directoryCoverRepositoryProvider.overrideWithValue(
          _FakeDirectoryCoverRepository(),
        ),
        directoryPreviewInheritedBookmarkProvider.overrideWith(
          (ref, path) => null,
        ),
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier('test-profile'),
        ),
      ],
    );
    addTearDown(container.dispose);
    final provider = directoryPreviewCatalogProvider(_query(directory.path));
    final subscription = container.listen<AsyncValue<DirectoryPreviewCatalog>>(
      provider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);

    expect((await container.read(provider.future)).isEmpty, isFalse);
    container.read(cacheEnabledProvider.notifier).state = false;
    await container.pump();

    expect((await container.read(provider.future)).isEmpty, isTrue);
  });

  test('probes no more than fifty automatic videos', () async {
    final directory = await Directory.systemTemp.createTemp(
      'media-fast-view-preview-video-limit-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final videos = <File>[];
    for (var index = 0; index < 51; index += 1) {
      videos.add(
        await _writeFile(
          directory,
          'video-${index.toString().padLeft(2, '0')}.mp4',
        ),
      );
    }
    final cache = _FakeThumbnailDiskCache(<String, String>{
      videos.last.path: '${directory.path}/last-cache.jpg',
    });
    final container = _createContainer(
      fileService: _FakeFileService(<String, List<FileSystemEntity>>{
        directory.path: videos,
      }),
      thumbnailDiskCache: cache,
    );
    addTearDown(container.dispose);

    final catalog = await container.read(
      directoryPreviewCatalogProvider(_query(directory.path)).future,
    );

    expect(catalog.isEmpty, isTrue);
    expect(cache.requests, hasLength(50));
    expect(cache.requests.last.path, videos[49].path);
  });

  test(
    'keeps an inherited bookmark active through custom metadata resolution',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'media-fast-view-preview-bookmark-',
      );
      addTearDown(() => root.delete(recursive: true));
      final directory = await Directory('${root.path}/child').create();
      final custom = await _writeFile(directory, 'chosen.mp4');
      final bookmarkAccess = _RecordingBookmarkAccess(root.path);
      final statPaths = <String>[];
      final fileService = _FakeFileService(
        <String, List<FileSystemEntity>>{
          directory.path: <FileSystemEntity>[custom],
        },
        onFileStat: (filePath) {
          statPaths.add(filePath);
          expect(filePath, custom.path);
          expect(bookmarkAccess.isAccessing, isTrue);
        },
      );
      final container = _createContainer(
        fileService: fileService,
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
        directoryCoverRepository: _FakeDirectoryCoverRepository(
          DirectoryCoverEntity.media(
            directoryPath: directory.path,
            sourceFileName: 'chosen.mp4',
            mediaType: MediaType.video,
            updatedAt: DateTime(2025),
          ),
        ),
        bookmarkAccess: bookmarkAccess,
        inheritedBookmark: 'inherited-bookmark',
      );
      addTearDown(container.dispose);

      final catalog = await container.read(
        directoryPreviewCatalogProvider(_query(directory.path)).future,
      );

      expect(catalog.primaryPreview?.bookmarkData, 'inherited-bookmark');
      expect(statPaths, <String>[custom.path]);
      expect(bookmarkAccess.startedBookmarks, <String>['inherited-bookmark']);
      expect(bookmarkAccess.stoppedBookmarks, <String>['inherited-bookmark']);
      expect(bookmarkAccess.isAccessing, isFalse);
    },
  );

  test(
    'refreshes a live catalog after a direct-child media mutation',
    () async {
      const directoryPath = '/tmp/catalog-mutation';
      final fileService = _FakeFileService(<String, List<FileSystemEntity>>{
        directoryPath: <FileSystemEntity>[File('$directoryPath/one.jpg')],
      });
      final container = _createContainer(
        fileService: fileService,
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
      );
      addTearDown(container.dispose);
      final provider = directoryPreviewCatalogProvider(_query(directoryPath));
      final subscription = container
          .listen<AsyncValue<DirectoryPreviewCatalog>>(
            provider,
            (_, __) {},
            fireImmediately: true,
          );
      addTearDown(subscription.close);

      expect(
        (await container.read(provider.future)).primaryPreview?.sourcePath,
        '$directoryPath/one.jpg',
      );
      fileService.contentsByPath[directoryPath] = <FileSystemEntity>[
        File('$directoryPath/two.jpg'),
      ];
      container.read(mediaMutationBusProvider.notifier).publishDeleted(
        <MediaEntity>[_media('$directoryPath/one.jpg')],
      );
      await container.pump();

      expect(
        (await container.read(provider.future)).primaryPreview?.sourcePath,
        '$directoryPath/two.jpg',
      );
      expect(fileService.readCountForPath(directoryPath), 2);
    },
  );

  test('refreshes a live catalog after changing its cover', () async {
    const directoryPath = '/tmp/catalog-cover-change';
    final repository = _FakeDirectoryCoverRepository();
    final fileService = _FakeFileService(<String, List<FileSystemEntity>>{
      directoryPath: <FileSystemEntity>[File('$directoryPath/one.jpg')],
    });
    final container = _createContainer(
      fileService: fileService,
      thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
      directoryCoverRepository: repository,
    );
    addTearDown(container.dispose);
    final provider = directoryPreviewCatalogProvider(_query(directoryPath));
    final subscription = container.listen<AsyncValue<DirectoryPreviewCatalog>>(
      provider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);

    expect((await container.read(provider.future)).isEmpty, isFalse);
    await container
        .read(directoryCoverControllerProvider(directoryPath).notifier)
        .setNoCover();
    await container.pump();

    expect((await container.read(provider.future)).isEmpty, isTrue);
    expect(fileService.readCountForPath(directoryPath), 1);
  });

  test('equal queries share one scan while live', () async {
    const directoryPath = '/tmp/catalog-shared-query';
    final fileService = _FakeFileService(<String, List<FileSystemEntity>>{
      directoryPath: <FileSystemEntity>[File('$directoryPath/one.jpg')],
    });
    final container = _createContainer(
      fileService: fileService,
      thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
    );
    addTearDown(container.dispose);
    final subscription = container.listen<AsyncValue<DirectoryPreviewCatalog>>(
      directoryPreviewCatalogProvider(_query(directoryPath)),
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);

    final first = await container.read(
      directoryPreviewCatalogProvider(_query(directoryPath)).future,
    );
    final second = await container.read(
      directoryPreviewCatalogProvider(_query(directoryPath)).future,
    );

    expect(first.primaryPreview?.sourcePath, '$directoryPath/one.jpg');
    expect(second.primaryPreview?.sourcePath, '$directoryPath/one.jpg');
    expect(fileService.readCountForPath(directoryPath), 1);
  });

  test(
    'refetches an idle catalog after the keep-alive window expires',
    () async {
      // Timing note: the catalog keep-alive is 500ms
      // (_previewProviderKeepAliveDuration). The delays below are
      // deliberately generous — 100ms of idle must NOT expire (5x margin
      // under the window) while 650ms of idle MUST (150ms past it) — so
      // ordinary CI jitter cannot flip either assertion. This file does not
      // run under FakeAsync, so wall-clock delays with wide margins are the
      // honest option; no production timing is asserted tightly.
      const directoryPath = '/tmp/catalog-expiry';
      final fileService = _FakeFileService(<String, List<FileSystemEntity>>{
        directoryPath: <FileSystemEntity>[File('$directoryPath/one.jpg')],
      });
      final container = _createContainer(
        fileService: fileService,
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
      );
      addTearDown(container.dispose);
      final provider = directoryPreviewCatalogProvider(_query(directoryPath));

      final firstSubscription = container
          .listen<AsyncValue<DirectoryPreviewCatalog>>(
            provider,
            (_, __) {},
            fireImmediately: true,
          );
      expect(
        (await container.read(provider.future)).primaryPreview?.sourcePath,
        '$directoryPath/one.jpg',
      );
      expect(fileService.readCountForPath(directoryPath), 1);
      firstSubscription.close();

      await Future<void>.delayed(const Duration(milliseconds: 100));
      await container.pump();
      final secondSubscription = container
          .listen<AsyncValue<DirectoryPreviewCatalog>>(
            provider,
            (_, __) {},
            fireImmediately: true,
          );
      expect(
        (await container.read(provider.future)).primaryPreview?.sourcePath,
        '$directoryPath/one.jpg',
      );
      expect(fileService.readCountForPath(directoryPath), 1);
      secondSubscription.close();

      await Future<void>.delayed(const Duration(milliseconds: 650));
      await container.pump();
      final thirdSubscription = container
          .listen<AsyncValue<DirectoryPreviewCatalog>>(
            provider,
            (_, __) {},
            fireImmediately: true,
          );
      addTearDown(thirdSubscription.close);
      expect(
        (await container.read(provider.future)).primaryPreview?.sourcePath,
        '$directoryPath/one.jpg',
      );
      expect(fileService.readCountForPath(directoryPath), 2);
    },
  );

  test('bounds concurrent catalog scans', () async {
    final gate = Completer<void>();
    var currentScans = 0;
    var maxConcurrentScans = 0;
    final contents = <String, List<FileSystemEntity>>{};
    for (var index = 0; index < 8; index += 1) {
      contents['/tmp/catalog-concurrency-$index'] = <FileSystemEntity>[];
    }
    final fileService = _BlockingFileService(contents, gate.future, (delta) {
      currentScans += delta;
      maxConcurrentScans = max(maxConcurrentScans, currentScans);
    });
    final container = _createContainer(
      fileService: fileService,
      thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
    );
    addTearDown(container.dispose);

    final futures = <Future<DirectoryPreviewCatalog>>[
      for (var index = 0; index < 8; index += 1)
        container.read(
          directoryPreviewCatalogProvider(
            _query('/tmp/catalog-concurrency-$index'),
          ).future,
        ),
    ];
    // Wait until the provider gate saturates: the first
    // [directoryPreviewCatalogMaxConcurrency] builds block in the scan gate
    // while the rest queue on the provider gate. Polling (instead of a fixed
    // sleep plus a single sample) keeps slow CI from missing the window and
    // keeps fast scheduling from sampling before every build has arrived.
    final target = min(8, directoryPreviewCatalogMaxConcurrency);
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (currentScans < target && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    // Saturation must actually be observed: without it the bound below would
    // pass vacuously on a serialized schedule instead of proving the limit.
    expect(currentScans, equals(target));
    expect(
      currentScans,
      lessThanOrEqualTo(directoryPreviewCatalogMaxConcurrency),
    );
    expect(
      maxConcurrentScans,
      lessThanOrEqualTo(directoryPreviewCatalogMaxConcurrency),
    );
    gate.complete();
    final catalogs = await Future.wait(futures);
    expect(catalogs, hasLength(8));
    expect(
      maxConcurrentScans,
      lessThanOrEqualTo(directoryPreviewCatalogMaxConcurrency),
    );
  });

  test(
    'a build cancelled after permit handover does not leak the permit',
    () async {
      // Gate-health regression test: cancelling in-flight catalog builds
      // (synchronously after the read, so the token dies while the build
      // is still working — at or just after its permit handover) must hand
      // every permit back. A leaked permit would strand one gate slot per
      // cancelled build until all four are gone and fresh builds queue
      // forever; this fails loudly via the timeout below instead.
      final contents = <String, List<FileSystemEntity>>{
        for (
          var index = 0;
          index < directoryPreviewCatalogMaxConcurrency;
          index += 1
        )
          '/tmp/catalog-cancel-$index': <FileSystemEntity>[
            File('/tmp/catalog-cancel-$index/one.jpg'),
          ],
        '/tmp/catalog-cancel-fresh': <FileSystemEntity>[
          File('/tmp/catalog-cancel-fresh/one.jpg'),
        ],
      };
      final container = _createContainer(
        fileService: _FakeFileService(contents),
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
      );
      addTearDown(container.dispose);

      for (
        var index = 0;
        index < directoryPreviewCatalogMaxConcurrency;
        index += 1
      ) {
        final provider = directoryPreviewCatalogProvider(
          _query('/tmp/catalog-cancel-$index'),
        );
        final subscription = container
            .listen<AsyncValue<DirectoryPreviewCatalog>>(
              provider,
              (_, __) {},
              fireImmediately: true,
            );
        final stale = container.read(provider.future);
        // Cancel the in-flight build after its permit handover.
        container.invalidate(provider);
        // The stale build still completes (with a discarded empty catalog).
        await stale;
        subscription.close();
        // Drop the rebuild so iterations do not share state.
        container.invalidate(provider);
      }

      // Every permit was handed out and must have come back: a fresh wave
      // of builds still runs instead of queueing forever on a leaked gate.
      final fresh = await container
          .read(
            directoryPreviewCatalogProvider(
              _query('/tmp/catalog-cancel-fresh'),
            ).future,
          )
          .timeout(const Duration(seconds: 10));
      expect(
        fresh.primaryPreview?.sourcePath,
        '/tmp/catalog-cancel-fresh/one.jpg',
      );
    },
  );
  test('does not rescan an unrelated directory after a mutation', () async {
    const directoryA = '/tmp/catalog-isolation-a';
    const directoryB = '/tmp/catalog-isolation-b';
    final fileService = _FakeFileService(<String, List<FileSystemEntity>>{
      directoryA: <FileSystemEntity>[File('$directoryA/one.jpg')],
      directoryB: <FileSystemEntity>[File('$directoryB/one.jpg')],
    });
    final container = _createContainer(
      fileService: fileService,
      thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
    );
    addTearDown(container.dispose);
    final providerA = directoryPreviewCatalogProvider(_query(directoryA));
    final subscriptionA = container.listen<AsyncValue<DirectoryPreviewCatalog>>(
      providerA,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscriptionA.close);
    final providerB = directoryPreviewCatalogProvider(_query(directoryB));
    final subscriptionB = container.listen<AsyncValue<DirectoryPreviewCatalog>>(
      providerB,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscriptionB.close);

    expect(
      (await container.read(providerA.future)).primaryPreview?.sourcePath,
      '$directoryA/one.jpg',
    );
    expect(fileService.readCountForPath(directoryA), 1);

    fileService.contentsByPath[directoryB] = <FileSystemEntity>[
      File('$directoryB/two.jpg'),
    ];
    container.read(mediaMutationBusProvider.notifier).publishDeleted(
      <MediaEntity>[_media('$directoryB/one.jpg')],
    );
    await container.pump();

    expect(
      (await container.read(providerB.future)).primaryPreview?.sourcePath,
      '$directoryB/two.jpg',
    );
    expect(fileService.readCountForPath(directoryB), 2);
    expect(fileService.readCountForPath(directoryA), 1);
  });

  test(
    'bounds path-revision bookkeeping without suppressing invalidations',
    () async {
      const directoryPath = '/tmp/catalog-rollover';
      final fileService = _FakeFileService(<String, List<FileSystemEntity>>{
        directoryPath: <FileSystemEntity>[File('$directoryPath/one.jpg')],
      });
      final container = _createContainer(
        fileService: fileService,
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
      );
      addTearDown(container.dispose);
      final revisions = container.read(
        directoryPreviewCatalogRevisionProvider.notifier,
      );

      final overflow = DirectoryPreviewCatalogRevisions.maxPathRevisions + 50;
      for (var index = 0; index < overflow; index += 1) {
        revisions.invalidateDirectory('/tmp/catalog-rollover-filler-$index');
      }
      // One more invalidation for the watched directory, then overflow again so
      // its entry is guaranteed to be evicted at least once.
      revisions.invalidateDirectory(directoryPath);
      final revisionBeforeEviction = container
          .read(directoryPreviewCatalogRevisionProvider)
          .revisionFor(directoryPath);
      for (var index = 0; index < overflow; index += 1) {
        revisions.invalidateDirectory('/tmp/catalog-rollover-second-$index');
      }

      final state = container.read(directoryPreviewCatalogRevisionProvider);
      expect(
        state.pathRevisions.length,
        lessThanOrEqualTo(DirectoryPreviewCatalogRevisions.maxPathRevisions),
      );
      // Eviction folds each dropped counter into globalRevision, so live
      // paths can only over-invalidate (move forward), never suppress.
      // The correct invariant is monotonicity, not exact equality.
      expect(
        state.revisionFor(directoryPath),
        greaterThanOrEqualTo(revisionBeforeEviction),
      );

      final provider = directoryPreviewCatalogProvider(_query(directoryPath));
      final subscription = container
          .listen<AsyncValue<DirectoryPreviewCatalog>>(
            provider,
            (_, __) {},
            fireImmediately: true,
          );
      addTearDown(subscription.close);
      expect(
        (await container.read(provider.future)).primaryPreview?.sourcePath,
        '$directoryPath/one.jpg',
      );
      expect(fileService.readCountForPath(directoryPath), 1);

      // An active invalidation after rollover still refreshes the live catalog.
      fileService.contentsByPath[directoryPath] = <FileSystemEntity>[
        File('$directoryPath/two.jpg'),
      ];
      revisions.invalidateDirectory(directoryPath);
      await container.pump();
      expect(
        (await container.read(provider.future)).primaryPreview?.sourcePath,
        '$directoryPath/two.jpg',
      );
      expect(fileService.readCountForPath(directoryPath), 2);
    },
  );

  test(
    'discards a disposed build instead of touching the filesystem',
    () async {
      const directoryPath = '/tmp/catalog-disposed-build';
      final scanGate = Completer<List<FileSystemEntity>>();
      final statPaths = <String>[];
      final fileService = _GatedFileService(
        <String, List<FileSystemEntity>>{
          directoryPath: <FileSystemEntity>[File('$directoryPath/one.jpg')],
        },
        scanGate.future,
        onFileStat: statPaths.add,
      );
      final container = _createContainer(
        fileService: fileService,
        thumbnailDiskCache: _FakeThumbnailDiskCache(<String, String>{}),
        directoryCoverRepository: _FakeDirectoryCoverRepository(
          DirectoryCoverEntity.media(
            directoryPath: directoryPath,
            sourceFileName: 'one.jpg',
            mediaType: MediaType.image,
            updatedAt: DateTime(2025),
          ),
        ),
      );

      final provider = directoryPreviewCatalogProvider(_query(directoryPath));
      final pending = container.read(provider.future);
      // Wait until the build has entered the in-flight scan, then dispose
      // underneath it: a deterministic gate instead of a fixed sleep.
      final scanDeadline = DateTime.now().add(const Duration(seconds: 10));
      while (fileService.scanCalls == 0 &&
          DateTime.now().isBefore(scanDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(fileService.scanCalls, 1);
      container.dispose();
      scanGate.complete(<FileSystemEntity>[File('$directoryPath/one.jpg')]);

      final catalog = await pending;
      expect(catalog.isEmpty, isTrue);
      // No custom metadata resolution ran after disposal.
      expect(statPaths, isEmpty);
    },
  );
}
