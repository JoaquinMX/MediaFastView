import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/thumbnails/data/native_thumbnail_generator.dart';
import 'package:media_fast_view/features/media_library/presentation/models/directory_preview.dart';
import 'package:media_fast_view/features/media_library/presentation/providers/directory_preview_catalog_invalidator.dart';
import 'package:media_fast_view/features/media_library/presentation/providers/directory_preview_providers.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_coordinator.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_disk_cache.dart';
import 'package:media_fast_view/features/thumbnails/domain/generate_thumbnails_use_case.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_batch_progress.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_batch_controller.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';

class _GenerateThumbnailsUseCaseFake extends Fake
    implements GenerateThumbnailsUseCase {
  @override
  Future<ThumbnailBatchProgress> call({
    required ThumbnailCancellationToken cancellationToken,
    ThumbnailBatchProgressCallback? onProgress,
  }) async {
    const result = ThumbnailBatchProgress(
      status: ThumbnailBatchStatus.completed,
      total: 0,
      completed: 0,
      generated: 0,
      cacheHits: 0,
      failed: 0,
    );
    onProgress?.call(result);
    return result;
  }
}

class _ThumbnailDiskCacheFake extends Fake implements ThumbnailDiskCache {
  int clearCalls = 0;

  @override
  Future<void> clear() async {
    clearCalls += 1;
  }
}

ProviderContainer _createContainer({
  required int Function() onPreviewBuild,
  required ThumbnailDiskCache thumbnailDiskCache,
}) {
  return ProviderContainer(
    overrides: <Override>[
      activeProfileIdProvider.overrideWith(
        () => ActiveProfileIdNotifier('profile-1'),
      ),
      thumbnailDiskCacheEnabledProvider.overrideWithValue(true),
      generateThumbnailsUseCaseProvider.overrideWithValue(
        _GenerateThumbnailsUseCaseFake(),
      ),
      thumbnailDiskCacheProvider.overrideWithValue(thumbnailDiskCache),
      directoryPreviewCatalogProvider.overrideWith((ref, query) {
        ref.watch(
          directoryPreviewCatalogPathRevisionProvider(query.directoryPath),
        );
        onPreviewBuild();
        return const DirectoryPreviewCatalog(previews: <DirectoryPreview>[]);
      }),
    ],
  );
}


MediaEntity _batchMedia(String path, MediaType type) {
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

class _BatchMediaRepositoryFake extends Fake implements MediaRepository {
  _BatchMediaRepositoryFake(this.media);

  List<MediaEntity> media;

  @override
  Future<List<MediaEntity>> getAllMedia() async => media;
}

class _BatchDirectoryRepositoryFake extends Fake
    implements DirectoryRepository {
  int calls = 0;

  @override
  Future<List<DirectoryEntity>> getDirectories() async {
    calls += 1;
    return const <DirectoryEntity>[];
  }
}

class _BatchGeneratorFake implements ThumbnailGenerator {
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

class _GatedBatchGeneratorFake implements ThumbnailGenerator {
  final List<ThumbnailRequest> requests = <ThumbnailRequest>[];
  Completer<NativeThumbnail>? gate;

  @override
  Future<NativeThumbnail> generate(
    ThumbnailRequest request, {
    required String requestId,
  }) async {
    requests.add(request);
    final pending = gate;
    if (pending != null) {
      await pending.future;
    }
    return NativeThumbnail(
      bytes: Uint8List.fromList(<int>[1, 2, 3]),
      fileExtension: 'jpg',
    );
  }

  @override
  Future<void> cancel(String requestId) async {}
}

Future<ProviderContainer> _createRealContainer({
  required List<MediaEntity> media,
  required ThumbnailGenerator generator,
  required Directory temporaryDirectory,
  required ThumbnailDiskCache cache,
  required ThumbnailCoordinator coordinator,
  required int Function() onPreviewBuild,
}) async {
  final useCase = GenerateThumbnailsUseCase(
    mediaRepository: _BatchMediaRepositoryFake(media),
    directoryRepository: _BatchDirectoryRepositoryFake(),
    coordinator: coordinator,
    cache: cache,
  );
  return ProviderContainer(
    overrides: <Override>[
      activeProfileIdProvider.overrideWith(
        () => ActiveProfileIdNotifier('profile-1'),
      ),
      thumbnailDiskCacheEnabledProvider.overrideWithValue(true),
      generateThumbnailsUseCaseProvider.overrideWithValue(useCase),
      thumbnailDiskCacheProvider.overrideWithValue(cache),
      directoryPreviewCatalogProvider.overrideWith((ref, query) {
        ref.watch(
          directoryPreviewCatalogPathRevisionProvider(query.directoryPath),
        );
        onPreviewBuild();
        return const DirectoryPreviewCatalog(previews: <DirectoryPreview>[]);
      }),
    ],
  );
}

Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 1000; i++) {
    if (condition()) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  throw StateError('Timed out waiting for condition');
}

void main() {
  test(
    'refreshes directory previews after batch generation finishes',
    () async {
      var previewBuilds = 0;
      final container = _createContainer(
        onPreviewBuild: () => previewBuilds += 1,
        thumbnailDiskCache: _ThumbnailDiskCacheFake(),
      );
      addTearDown(container.dispose);
      final provider = directoryPreviewCatalogProvider(
        const DirectoryPreviewCatalogQuery(directoryPath: '/library/folder'),
      );
      final subscription = container
          .listen<AsyncValue<DirectoryPreviewCatalog>>(
            provider,
            (_, __) {},
            fireImmediately: true,
          );
      addTearDown(subscription.close);
      await container.read(provider.future);

      await container.read(thumbnailBatchControllerProvider.notifier).start();
      await container.pump();
      await container.read(provider.future);

      expect(previewBuilds, 2);
    },
  );

  test('refreshes directory previews after clearing the cache', () async {
    var previewBuilds = 0;
    final thumbnailDiskCache = _ThumbnailDiskCacheFake();
    final container = _createContainer(
      onPreviewBuild: () => previewBuilds += 1,
      thumbnailDiskCache: thumbnailDiskCache,
    );
    addTearDown(container.dispose);
    final provider = directoryPreviewCatalogProvider(
      const DirectoryPreviewCatalogQuery(directoryPath: '/library/folder'),
    );
    final subscription = container.listen<AsyncValue<DirectoryPreviewCatalog>>(
      provider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    await container.read(provider.future);

    final cleared = await container
        .read(thumbnailBatchControllerProvider.notifier)
        .clearCache();
    await container.pump();
    await container.read(provider.future);

    expect(cleared, isTrue);
    expect(thumbnailDiskCache.clearCalls, 1);
    expect(previewBuilds, 2);
  });

  test('completes a real batch and refreshes previews', () async {
    final temporaryDirectory = await Directory.systemTemp.createTemp(
      'media-fast-view-batch-controller-',
    );
    addTearDown(() async {
      if (await temporaryDirectory.exists()) {
        await temporaryDirectory.delete(recursive: true);
      }
    });
    final cache = ThumbnailDiskCache(
      directoryResolver: () async => temporaryDirectory,
    );
    final generator = _BatchGeneratorFake();
    final coordinator = ThumbnailCoordinator(
      generator: generator,
      cache: cache,
    );
    addTearDown(coordinator.dispose);
    var previewBuilds = 0;
    final container = await _createRealContainer(
      media: <MediaEntity>[
        _batchMedia('/Photos/first.jpg', MediaType.image),
        _batchMedia('/Photos/second.mov', MediaType.video),
      ],
      generator: generator,
      temporaryDirectory: temporaryDirectory,
      cache: cache,
      coordinator: coordinator,
      onPreviewBuild: () => previewBuilds += 1,
    );
    addTearDown(container.dispose);
    final provider = directoryPreviewCatalogProvider(
      const DirectoryPreviewCatalogQuery(directoryPath: '/library/folder'),
    );
    final subscription = container.listen<AsyncValue<DirectoryPreviewCatalog>>(
      provider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    await container.read(provider.future);

    await container.read(thumbnailBatchControllerProvider.notifier).start();
    await container.pump();
    await container.read(provider.future);

    final state = container.read(thumbnailBatchControllerProvider);
    expect(state.status, ThumbnailBatchStatus.completed);
    expect(state.total, 2);
    expect(state.completed, 2);
    expect(state.generated, 2);
    expect(state.failed, 0);
    expect(generator.requests, hasLength(2));
    expect(previewBuilds, 2);
  });

  test('second real run replaces the stale summary', () async {
    final temporaryDirectory = await Directory.systemTemp.createTemp(
      'media-fast-view-batch-controller-stale-',
    );
    addTearDown(() async {
      if (await temporaryDirectory.exists()) {
        await temporaryDirectory.delete(recursive: true);
      }
    });
    final cache = ThumbnailDiskCache(
      directoryResolver: () async => temporaryDirectory,
    );
    final generator = _BatchGeneratorFake();
    final coordinator = ThumbnailCoordinator(
      generator: generator,
      cache: cache,
    );
    addTearDown(coordinator.dispose);
    final mediaRepository = _BatchMediaRepositoryFake(<MediaEntity>[
      _batchMedia('/Photos/only.jpg', MediaType.image),
    ]);
    final useCase = GenerateThumbnailsUseCase(
      mediaRepository: mediaRepository,
      directoryRepository: _BatchDirectoryRepositoryFake(),
      coordinator: coordinator,
      cache: cache,
    );
    final container = ProviderContainer(
      overrides: <Override>[
        activeProfileIdProvider.overrideWith(
          () => ActiveProfileIdNotifier('profile-1'),
        ),
        thumbnailDiskCacheEnabledProvider.overrideWithValue(true),
        generateThumbnailsUseCaseProvider.overrideWithValue(useCase),
        thumbnailDiskCacheProvider.overrideWithValue(cache),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(thumbnailBatchControllerProvider.notifier);

    await notifier.start();
    expect(
      container.read(thumbnailBatchControllerProvider).total,
      1,
    );

    mediaRepository.media = <MediaEntity>[
      _batchMedia('/Photos/first.jpg', MediaType.image),
      _batchMedia('/Photos/second.jpg', MediaType.image),
      _batchMedia('/Photos/third.mov', MediaType.video),
    ];
    await notifier.start();

    final state = container.read(thumbnailBatchControllerProvider);
    expect(state.status, ThumbnailBatchStatus.completed);
    expect(state.total, 3);
    expect(state.completed, 3);
  });

  test(
    'cancel preserves cancelling until the gated run settles as cancelled',
    () async {
      final temporaryDirectory = await Directory.systemTemp.createTemp(
        'media-fast-view-batch-controller-cancel-',
      );
      addTearDown(() async {
        if (await temporaryDirectory.exists()) {
          await temporaryDirectory.delete(recursive: true);
        }
      });
      final cache = ThumbnailDiskCache(
        directoryResolver: () async => temporaryDirectory,
      );
      final generator = _GatedBatchGeneratorFake()
        ..gate = Completer<NativeThumbnail>();
      final coordinator = ThumbnailCoordinator(
        generator: generator,
        cache: cache,
      );
      addTearDown(coordinator.dispose);
      var previewBuilds = 0;
      final container = await _createRealContainer(
        media: <MediaEntity>[
          _batchMedia('/Photos/first.jpg', MediaType.image),
          _batchMedia('/Photos/second.jpg', MediaType.image),
        ],
        generator: generator,
        temporaryDirectory: temporaryDirectory,
        cache: cache,
        coordinator: coordinator,
        onPreviewBuild: () => previewBuilds += 1,
      );
      addTearDown(container.dispose);
      final notifier = container.read(
        thumbnailBatchControllerProvider.notifier,
      );

      final future = notifier.start();
      await _waitFor(() => generator.requests.isNotEmpty);
      expect(
        container.read(thumbnailBatchControllerProvider).status,
        ThumbnailBatchStatus.running,
      );

      notifier.cancel();
      expect(
        container.read(thumbnailBatchControllerProvider).status,
        ThumbnailBatchStatus.cancelling,
      );

      final gate = generator.gate!;
      generator.gate = null;
      gate.complete(
        NativeThumbnail(
          bytes: Uint8List.fromList(<int>[1, 2, 3]),
          fileExtension: 'jpg',
        ),
      );
      await future;

      final state = container.read(thumbnailBatchControllerProvider);
      expect(state.status, ThumbnailBatchStatus.cancelled);
      expect(state.total, 2);
      expect(state.completed, 0);
      expect(generator.requests, hasLength(1));
    },
  );

  test('disposing mid-run cancels in-flight work without throwing', () async {
    final temporaryDirectory = await Directory.systemTemp.createTemp(
      'media-fast-view-batch-controller-dispose-',
    );
    addTearDown(() async {
      if (await temporaryDirectory.exists()) {
        await temporaryDirectory.delete(recursive: true);
      }
    });
    final cache = ThumbnailDiskCache(
      directoryResolver: () async => temporaryDirectory,
    );
    final generator = _GatedBatchGeneratorFake()
      ..gate = Completer<NativeThumbnail>();
    final coordinator = ThumbnailCoordinator(
      generator: generator,
      cache: cache,
    );
    addTearDown(coordinator.dispose);
    var previewBuilds = 0;
    final container = await _createRealContainer(
      media: <MediaEntity>[
        _batchMedia('/Photos/first.jpg', MediaType.image),
      ],
      generator: generator,
      temporaryDirectory: temporaryDirectory,
      cache: cache,
      coordinator: coordinator,
      onPreviewBuild: () => previewBuilds += 1,
    );
    final notifier = container.read(
      thumbnailBatchControllerProvider.notifier,
    );

    final future = notifier.start();
    await _waitFor(() => generator.requests.isNotEmpty);

    container.dispose();
    final gate = generator.gate!;
    generator.gate = null;
    gate.complete(
      NativeThumbnail(
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
        fileExtension: 'jpg',
      ),
    );
    await future;
  });
}
