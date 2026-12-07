import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/thumbnails/data/native_thumbnail_generator.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_coordinator.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_disk_cache.dart';
import 'package:media_fast_view/features/thumbnails/domain/generate_thumbnails_use_case.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_batch_progress.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';

class _MediaRepositoryFake extends Fake implements MediaRepository {
  _MediaRepositoryFake(this.media);

  final List<MediaEntity> media;

  @override
  Future<List<MediaEntity>> getAllMedia() async => media;
}

class _DirectoryRepositoryFake extends Fake implements DirectoryRepository {
  _DirectoryRepositoryFake(this.directories);

  final List<DirectoryEntity> directories;

  @override
  Future<List<DirectoryEntity>> getDirectories() async => directories;
}

class _GeneratorFake implements ThumbnailGenerator {
  final List<ThumbnailRequest> requests = <ThumbnailRequest>[];

  @override
  Future<NativeThumbnail> generate(
    ThumbnailRequest request, {
    required String requestId,
  }) async {
    requests.add(request);
    return NativeThumbnail(
      bytes: Uint8List.fromList(<int>[1, 2, 3]),
      fileExtension: 'jpg',
    );
  }

  @override
  Future<void> cancel(String requestId) async {}
}

class _FailingWriteCache extends ThumbnailDiskCache {
  _FailingWriteCache({required super.directoryResolver});

  @override
  Future<File> writeForKey(String key, List<int> bytes) {
    throw const FileSystemException('Disk unavailable');
  }
}

class _TrimCountingCache extends ThumbnailDiskCache {
  _TrimCountingCache({required super.directoryResolver});

  int trims = 0;

  @override
  Future<void> trim() {
    trims += 1;
    return super.trim();
  }
}

class _CountingMediaRepositoryFake extends Fake implements MediaRepository {
  _CountingMediaRepositoryFake(this.media);

  final List<MediaEntity> media;
  int calls = 0;

  @override
  Future<List<MediaEntity>> getAllMedia() async {
    calls += 1;
    return media;
  }
}

class _CancellingMediaRepositoryFake extends Fake implements MediaRepository {
  _CancellingMediaRepositoryFake(this.media, this.token);

  final List<MediaEntity> media;
  final ThumbnailCancellationToken token;
  int calls = 0;

  @override
  Future<List<MediaEntity>> getAllMedia() async {
    calls += 1;
    token.cancel();
    return media;
  }
}

class _CountingDirectoryRepositoryFake extends Fake
    implements DirectoryRepository {
  _CountingDirectoryRepositoryFake(this.directories);

  final List<DirectoryEntity> directories;
  int calls = 0;

  @override
  Future<List<DirectoryEntity>> getDirectories() async {
    calls += 1;
    return directories;
  }
}

class _ThrowingDirectoryRepositoryFake extends Fake
    implements DirectoryRepository {
  @override
  Future<List<DirectoryEntity>> getDirectories() async {
    throw StateError(
      'getDirectories must be skipped for empty supported-media sets',
    );
  }
}

class _CancelledGeneratorFake implements ThumbnailGenerator {
  int calls = 0;

  @override
  Future<NativeThumbnail> generate(
    ThumbnailRequest request, {
    required String requestId,
  }) async {
    calls += 1;
    throw const ThumbnailCancelledException();
  }

  @override
  Future<void> cancel(String requestId) async {}
}

class _FlakyGeneratorFake implements ThumbnailGenerator {
  final List<ThumbnailRequest> requests = <ThumbnailRequest>[];
  int calls = 0;

  @override
  Future<NativeThumbnail> generate(
    ThumbnailRequest request, {
    required String requestId,
  }) async {
    calls += 1;
    requests.add(request);
    if (calls == 1) {
      throw Exception('decode failed');
    }
    return NativeThumbnail(
      bytes: Uint8List.fromList(<int>[1, 2, 3]),
      fileExtension: 'jpg',
    );
  }

  @override
  Future<void> cancel(String requestId) async {}
}

MediaEntity _media(String path, MediaType type) {
  return MediaEntity(
    id: path,
    path: path,
    name: path.split('/').last,
    type: type,
    size: 10,
    lastModified: DateTime.utc(2025),
    tagIds: const <String>[],
    directoryId: 'library',
  );
}

void main() {
  late Directory temporaryDirectory;
  late ThumbnailDiskCache cache;
  late _GeneratorFake generator;
  late ThumbnailCoordinator coordinator;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'media-fast-view-thumbnail-batch-',
    );
    cache = ThumbnailDiskCache(
      directoryResolver: () async => temporaryDirectory,
    );
    generator = _GeneratorFake();
    coordinator = ThumbnailCoordinator(generator: generator, cache: cache);
  });

  tearDown(() async {
    await coordinator.dispose();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test(
    'generates only images and videos with the enclosing bookmark',
    () async {
      final mediaRepository = _MediaRepositoryFake(<MediaEntity>[
        _media('/Photos/2025/image.jpg', MediaType.image),
        _media('/Photos/2025/video.mov', MediaType.video),
        _media('/Photos/notes.txt', MediaType.text),
      ]);
      final directoryRepository = _DirectoryRepositoryFake(<DirectoryEntity>[
        DirectoryEntity(
          id: 'photos',
          path: '/Photos',
          name: 'Photos',
          thumbnailPath: null,
          tagIds: const <String>[],
          lastModified: DateTime.utc(2025),
          bookmarkData: 'photos-bookmark',
        ),
      ]);
      final progressEvents = <ThumbnailBatchProgress>[];
      final useCase = GenerateThumbnailsUseCase(
        mediaRepository: mediaRepository,
        directoryRepository: directoryRepository,
        coordinator: coordinator,
        cache: cache,
      );

      final result = await useCase(
        cancellationToken: ThumbnailCancellationToken(),
        onProgress: progressEvents.add,
      );

      expect(result.status, ThumbnailBatchStatus.completed);
      expect(result.total, 2);
      expect(result.completed, 2);
      expect(result.generated, 2);
      expect(result.failed, 0);
      expect(generator.requests, hasLength(2));
      expect(
        generator.requests.map((request) => request.bookmarkData).toSet(),
        <String?>{'photos-bookmark'},
      );
      expect(
        generator.requests.map((request) => request.thumbnailSize).toSet(),
        <ThumbnailSize>{ThumbnailSize.medium},
      );
      expect(progressEvents.last.status, ThumbnailBatchStatus.completed);
    },
  );

  test('reports existing entries as cache hits on a second run', () async {
    final useCase = GenerateThumbnailsUseCase(
      mediaRepository: _MediaRepositoryFake(<MediaEntity>[
        _media('/Photos/image.jpg', MediaType.image),
      ]),
      directoryRepository: _DirectoryRepositoryFake(const <DirectoryEntity>[]),
      coordinator: coordinator,
      cache: cache,
    );

    await useCase(cancellationToken: ThumbnailCancellationToken());
    final result = await useCase(
      cancellationToken: ThumbnailCancellationToken(),
    );

    expect(result.cacheHits, 1);
    expect(result.generated, 0);
    expect(generator.requests, hasLength(1));
  });

  test(
    'reports a failed disk write instead of a generated cache entry',
    () async {
      final failingCache = _FailingWriteCache(
        directoryResolver: () async => temporaryDirectory,
      );
      final failingCoordinator = ThumbnailCoordinator(
        generator: generator,
        cache: failingCache,
      );
      addTearDown(failingCoordinator.dispose);
      final useCase = GenerateThumbnailsUseCase(
        mediaRepository: _MediaRepositoryFake(<MediaEntity>[
          _media('/Photos/image.jpg', MediaType.image),
        ]),
        directoryRepository: _DirectoryRepositoryFake(
          const <DirectoryEntity>[],
        ),
        coordinator: failingCoordinator,
        cache: failingCache,
      );

      final result = await useCase(
        cancellationToken: ThumbnailCancellationToken(),
      );

      expect(result.completed, 1);
      expect(result.generated, 0);
      expect(result.failed, 1);
    },
  );

  test(
    'pre-cancelled token skips repository loads and reports cancelled',
    () async {
      final mediaRepository = _CountingMediaRepositoryFake(<MediaEntity>[
        _media('/Photos/image.jpg', MediaType.image),
      ]);
      final directoryRepository = _CountingDirectoryRepositoryFake(
        const <DirectoryEntity>[],
      );
      final progressEvents = <ThumbnailBatchProgress>[];
      final useCase = GenerateThumbnailsUseCase(
        mediaRepository: mediaRepository,
        directoryRepository: directoryRepository,
        coordinator: coordinator,
        cache: cache,
      );
      final token = ThumbnailCancellationToken()..cancel();

      final result = await useCase(
        cancellationToken: token,
        onProgress: progressEvents.add,
      );

      expect(result.status, ThumbnailBatchStatus.cancelled);
      expect(result.total, 0);
      expect(result.completed, 0);
      expect(mediaRepository.calls, 0);
      expect(directoryRepository.calls, 0);
      expect(generator.requests, isEmpty);
      expect(progressEvents, hasLength(1));
      expect(progressEvents.single.status, ThumbnailBatchStatus.cancelled);
    },
  );

  test(
    'cancelled token between repository loads skips directory loading',
    () async {
      final token = ThumbnailCancellationToken();
      final mediaRepository = _CancellingMediaRepositoryFake(<MediaEntity>[
        _media('/Photos/image.jpg', MediaType.image),
      ], token);
      final directoryRepository = _CountingDirectoryRepositoryFake(
        const <DirectoryEntity>[],
      );
      final progressEvents = <ThumbnailBatchProgress>[];
      final useCase = GenerateThumbnailsUseCase(
        mediaRepository: mediaRepository,
        directoryRepository: directoryRepository,
        coordinator: coordinator,
        cache: cache,
      );

      final result = await useCase(
        cancellationToken: token,
        onProgress: progressEvents.add,
      );

      expect(mediaRepository.calls, 1);
      expect(directoryRepository.calls, 0);
      expect(generator.requests, isEmpty);
      expect(result.status, ThumbnailBatchStatus.cancelled);
      expect(result.total, 1);
      expect(result.completed, 0);
      expect(progressEvents.last.status, ThumbnailBatchStatus.cancelled);
    },
  );

  test('skips directory loading when no media supports thumbnails', () async {
    final progressEvents = <ThumbnailBatchProgress>[];
    final useCase = GenerateThumbnailsUseCase(
      mediaRepository: _MediaRepositoryFake(<MediaEntity>[
        _media('/Photos/notes.txt', MediaType.text),
      ]),
      directoryRepository: _ThrowingDirectoryRepositoryFake(),
      coordinator: coordinator,
      cache: cache,
    );

    final result = await useCase(
      cancellationToken: ThumbnailCancellationToken(),
      onProgress: progressEvents.add,
    );

    expect(result.status, ThumbnailBatchStatus.completed);
    expect(result.total, 0);
    expect(result.completed, 0);
    expect(generator.requests, isEmpty);
    expect(progressEvents.first.status, ThumbnailBatchStatus.running);
    expect(progressEvents.last.status, ThumbnailBatchStatus.completed);
  });

  test(
    'reports cancelled when the coordinator throws without token cancel',
    () async {
      final throwingCoordinator = ThumbnailCoordinator(
        generator: _CancelledGeneratorFake(),
        cache: cache,
      );
      addTearDown(throwingCoordinator.dispose);
      final progressEvents = <ThumbnailBatchProgress>[];
      final useCase = GenerateThumbnailsUseCase(
        mediaRepository: _MediaRepositoryFake(<MediaEntity>[
          _media('/Photos/image.jpg', MediaType.image),
        ]),
        directoryRepository: _DirectoryRepositoryFake(
          const <DirectoryEntity>[],
        ),
        coordinator: throwingCoordinator,
        cache: cache,
      );

      final result = await useCase(
        cancellationToken: ThumbnailCancellationToken(),
        onProgress: progressEvents.add,
      );

      expect(result.status, ThumbnailBatchStatus.cancelled);
      expect(result.total, 1);
      expect(result.completed, 0);
      expect(result.generated, 0);
      expect(result.failed, 0);
      expect(progressEvents.last.status, ThumbnailBatchStatus.cancelled);
    },
  );

  test('continues the serial run after a per-item failure', () async {
    final flakyGenerator = _FlakyGeneratorFake();
    final serialCoordinator = ThumbnailCoordinator(
      generator: flakyGenerator,
      cache: cache,
    );
    addTearDown(serialCoordinator.dispose);
    final useCase = GenerateThumbnailsUseCase(
      mediaRepository: _MediaRepositoryFake(<MediaEntity>[
        _media('/Photos/first.jpg', MediaType.image),
        _media('/Photos/second.jpg', MediaType.image),
      ]),
      directoryRepository: _DirectoryRepositoryFake(const <DirectoryEntity>[]),
      coordinator: serialCoordinator,
      cache: cache,
    );

    final result = await useCase(
      cancellationToken: ThumbnailCancellationToken(),
    );

    expect(result.status, ThumbnailBatchStatus.completed);
    expect(result.total, 2);
    expect(result.completed, 2);
    expect(result.failed, 1);
    expect(result.generated, 1);
    expect(flakyGenerator.calls, 2);
    expect(flakyGenerator.requests, hasLength(2));
    expect(
      flakyGenerator.requests.map((request) => request.thumbnailSize).toSet(),
      <ThumbnailSize>{ThumbnailSize.medium},
    );
  });

  test('pre-cancelled batch skips trim and reports cancelled', () async {
    final countingCache = _TrimCountingCache(
      directoryResolver: () async => temporaryDirectory,
    );
    final countingCoordinator = ThumbnailCoordinator(
      generator: generator,
      cache: countingCache,
    );
    addTearDown(countingCoordinator.dispose);
    final mediaRepository = _CountingMediaRepositoryFake(<MediaEntity>[
      _media('/Photos/image.jpg', MediaType.image),
    ]);
    final directoryRepository = _CountingDirectoryRepositoryFake(
      const <DirectoryEntity>[],
    );
    final useCase = GenerateThumbnailsUseCase(
      mediaRepository: mediaRepository,
      directoryRepository: directoryRepository,
      coordinator: countingCoordinator,
      cache: countingCache,
    );
    final token = ThumbnailCancellationToken()..cancel();

    final result = await useCase(cancellationToken: token);

    expect(result.status, ThumbnailBatchStatus.cancelled);
    expect(result.total, 0);
    expect(result.completed, 0);
    expect(mediaRepository.calls, 0);
    expect(directoryRepository.calls, 0);
    expect(generator.requests, isEmpty);
    expect(countingCache.trims, 0);
  });

  test('cancelled batch skips trim when nothing was attempted', () async {
    final countingCache = _TrimCountingCache(
      directoryResolver: () async => temporaryDirectory,
    );
    final countingCoordinator = ThumbnailCoordinator(
      generator: generator,
      cache: countingCache,
    );
    addTearDown(countingCoordinator.dispose);
    final token = ThumbnailCancellationToken();
    final mediaRepository = _CancellingMediaRepositoryFake(<MediaEntity>[
      _media('/Photos/image.jpg', MediaType.image),
    ], token);
    final useCase = GenerateThumbnailsUseCase(
      mediaRepository: mediaRepository,
      directoryRepository: _CountingDirectoryRepositoryFake(
        const <DirectoryEntity>[],
      ),
      coordinator: countingCoordinator,
      cache: countingCache,
    );

    final result = await useCase(cancellationToken: token);

    expect(result.status, ThumbnailBatchStatus.cancelled);
    expect(result.completed, 0);
    expect(generator.requests, isEmpty);
    expect(countingCache.trims, 0);
  });

  test('empty batch skips trim and reports completed', () async {
    final countingCache = _TrimCountingCache(
      directoryResolver: () async => temporaryDirectory,
    );
    final countingCoordinator = ThumbnailCoordinator(
      generator: generator,
      cache: countingCache,
    );
    addTearDown(countingCoordinator.dispose);
    final progressEvents = <ThumbnailBatchProgress>[];
    final useCase = GenerateThumbnailsUseCase(
      mediaRepository: _MediaRepositoryFake(<MediaEntity>[
        _media('/Photos/notes.txt', MediaType.text),
      ]),
      directoryRepository: _ThrowingDirectoryRepositoryFake(),
      coordinator: countingCoordinator,
      cache: countingCache,
    );

    final result = await useCase(
      cancellationToken: ThumbnailCancellationToken(),
      onProgress: progressEvents.add,
    );

    expect(result.status, ThumbnailBatchStatus.completed);
    expect(result.total, 0);
    expect(generator.requests, isEmpty);
    expect(countingCache.trims, 0);
    expect(progressEvents.first.status, ThumbnailBatchStatus.running);
    expect(progressEvents.last.status, ThumbnailBatchStatus.completed);
  });

  test('batch that attempts work still trims once before reporting', () async {
    final countingCache = _TrimCountingCache(
      directoryResolver: () async => temporaryDirectory,
    );
    final countingCoordinator = ThumbnailCoordinator(
      generator: generator,
      cache: countingCache,
    );
    addTearDown(countingCoordinator.dispose);
    final useCase = GenerateThumbnailsUseCase(
      mediaRepository: _MediaRepositoryFake(<MediaEntity>[
        _media('/Photos/image.jpg', MediaType.image),
      ]),
      directoryRepository: _DirectoryRepositoryFake(const <DirectoryEntity>[]),
      coordinator: countingCoordinator,
      cache: countingCache,
    );

    final result = await useCase(
      cancellationToken: ThumbnailCancellationToken(),
    );

    expect(result.status, ThumbnailBatchStatus.completed);
    expect(result.total, 1);
    expect(result.generated, 1);
    expect(countingCache.trims, 1);
  });

  test('resolves the deepest bookmarked root for nested libraries', () async {
    DirectoryEntity directory(String id, String path, {String? bookmark}) {
      return DirectoryEntity(
        id: id,
        path: path,
        name: id,
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime.utc(2025),
        bookmarkData: bookmark,
      );
    }

    final useCase = GenerateThumbnailsUseCase(
      mediaRepository: _MediaRepositoryFake(<MediaEntity>[
        _media('/Photos/2024/nested.jpg', MediaType.image),
        _media('/Photos/top.jpg', MediaType.image),
        _media('/Unrelated/outside.jpg', MediaType.image),
        // Shares a string prefix with /Photos but is not inside it:
        // containment is p.isWithin, never startsWith.
        _media('/Photos-archive/stray.jpg', MediaType.image),
      ]),
      directoryRepository: _DirectoryRepositoryFake(<DirectoryEntity>[
        directory('root', '/Photos', bookmark: 'root-bookmark'),
        directory('nested', '/Photos/2024', bookmark: 'nested-bookmark'),
        // Bookmark-less directories never resolve, however deep.
        directory('plain', '/Unrelated'),
      ]),
      coordinator: coordinator,
      cache: cache,
    );

    final result = await useCase(
      cancellationToken: ThumbnailCancellationToken(),
    );

    expect(result.status, ThumbnailBatchStatus.completed);
    expect(result.total, 4);
    expect(generator.requests, hasLength(4));
    final bookmarksByPath = <String, String?>{
      for (final request in generator.requests)
        request.path: request.bookmarkData,
    };
    // Deepest covering root wins; uncovered paths resolve to null.
    expect(bookmarksByPath['/Photos/2024/nested.jpg'], 'nested-bookmark');
    expect(bookmarksByPath['/Photos/top.jpg'], 'root-bookmark');
    expect(bookmarksByPath['/Unrelated/outside.jpg'], isNull);
    expect(bookmarksByPath['/Photos-archive/stray.jpg'], isNull);
  });

  test(
    'equal-length roots keep directory order; empty bookmark is kept',
    () async {
      DirectoryEntity directory(String id, String path, {String? bookmark}) {
        return DirectoryEntity(
          id: id,
          path: path,
          name: id,
          thumbnailPath: null,
          tagIds: const <String>[],
          lastModified: DateTime.utc(2025),
          bookmarkData: bookmark,
        );
      }

      final useCase = GenerateThumbnailsUseCase(
        mediaRepository: _MediaRepositoryFake(<MediaEntity>[
          _media('/Photos/dup.jpg', MediaType.image),
          _media('/Empty/e.jpg', MediaType.image),
        ]),
        directoryRepository: _DirectoryRepositoryFake(<DirectoryEntity>[
          // Same path twice: the tie-break keeps the first directory.
          directory('first', '/Photos', bookmark: 'first-bookmark'),
          directory('second', '/Photos', bookmark: 'second-bookmark'),
          // Empty string is a bookmark, not a missing one — same as the
          // retired resolveBookmarkForPath helper, which only skipped null.
          directory('empty', '/Empty', bookmark: ''),
        ]),
        coordinator: coordinator,
        cache: cache,
      );

      final result = await useCase(
        cancellationToken: ThumbnailCancellationToken(),
      );

      expect(result.status, ThumbnailBatchStatus.completed);
      expect(generator.requests, hasLength(2));
      final bookmarksByPath = <String, String?>{
        for (final request in generator.requests)
          request.path: request.bookmarkData,
      };
      expect(bookmarksByPath['/Photos/dup.jpg'], 'first-bookmark');
      expect(bookmarksByPath['/Empty/e.jpg'], '');
    },
  );
}
