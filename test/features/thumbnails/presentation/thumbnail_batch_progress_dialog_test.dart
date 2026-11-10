import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_batch_controller.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_batch_progress_dialog.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';

MediaEntity _dialogMedia(String path, MediaType type) {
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

class _DialogMediaRepositoryFake extends Fake implements MediaRepository {
  _DialogMediaRepositoryFake(this.media);

  final List<MediaEntity> media;

  @override
  Future<List<MediaEntity>> getAllMedia() async => media;
}

class _DialogDirectoryRepositoryFake extends Fake
    implements DirectoryRepository {
  @override
  Future<List<DirectoryEntity>> getDirectories() async =>
      const <DirectoryEntity>[];
}

class _ImmediateDialogGeneratorFake implements ThumbnailGenerator {
  final List<ThumbnailRequest> requests = <ThumbnailRequest>[];

  @override
  Future<NativeThumbnail> generate(
    covariant ThumbnailRequest request, {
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

class _DialogHarness {
  _DialogHarness._({
    required this.temporaryDirectory,
    required this.cache,
    required this.coordinator,
    required this.container,
  });

  final Directory temporaryDirectory;
  final ThumbnailDiskCache cache;
  final ThumbnailCoordinator coordinator;
  final ProviderContainer container;
}

Future<_DialogHarness> _createHarness({
  required List<MediaEntity> media,
  required ThumbnailGenerator generator,
}) async {
  final temporaryDirectory = await Directory.systemTemp.createTemp(
    'media-fast-view-batch-dialog-',
  );
  final cache = ThumbnailDiskCache(
    directoryResolver: () async => temporaryDirectory,
  );
  final coordinator = ThumbnailCoordinator(
    generator: generator,
    cache: cache,
  );
  final useCase = GenerateThumbnailsUseCase(
    mediaRepository: _DialogMediaRepositoryFake(media),
    directoryRepository: _DialogDirectoryRepositoryFake(),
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
  return _DialogHarness._(
    temporaryDirectory: temporaryDirectory,
    cache: cache,
    coordinator: coordinator,
    container: container,
  );
}

Future<void> _disposeHarness(_DialogHarness harness) async {
  harness.container.dispose();
  await harness.coordinator.dispose();
  if (await harness.temporaryDirectory.exists()) {
    await harness.temporaryDirectory.delete(recursive: true);
  }
}

/// Test controller that drives the real dialog without touching the real
/// coordinator or disk cache, so widget tests never perform real filesystem
/// IO inside the FakeAsync zone. [cancel] is inherited from the real
/// [ThumbnailBatchController]; only [start] is neutralised and state is
/// exposed for scripted progress ticks.
class _DialogTestController extends ThumbnailBatchController {
  _DialogTestController(this.initial);

  final ThumbnailBatchProgress initial;

  @override
  ThumbnailBatchProgress build() => initial;

  void show(ThumbnailBatchProgress next) {
    state = next;
  }

  @override
  Future<void> start() async {}
}

ProviderContainer _stubContainer(_DialogTestController controller) {
  return ProviderContainer(
    overrides: <Override>[
      activeProfileIdProvider.overrideWith(
        () => ActiveProfileIdNotifier('profile-1'),
      ),
      thumbnailDiskCacheEnabledProvider.overrideWithValue(true),
      thumbnailBatchControllerProvider.overrideWith(() => controller),
    ],
  );
}

Future<void> _pumpStubDialog(
  WidgetTester tester,
  ProviderContainer container,
) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: ThumbnailBatchProgressDialog()),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  test(
    'status selection stays quiet while per-item progress ticks fire',
    () async {
      final generator = _ImmediateDialogGeneratorFake();
      final harness = await _createHarness(
        media: <MediaEntity>[
          _dialogMedia('/Photos/first.jpg', MediaType.image),
          _dialogMedia('/Photos/second.mov', MediaType.video),
        ],
        generator: generator,
      );
      addTearDown(() => _disposeHarness(harness));
      final provider = thumbnailBatchControllerProvider;
      var statusFires = 0;
      final statusSubscription = harness.container.listen<ThumbnailBatchStatus>(
        provider.select((progress) => progress.status),
        (_, __) {
          statusFires += 1;
        },
      );
      addTearDown(statusSubscription.close);
      var completedFires = 0;
      final completedSubscription = harness.container.listen<int>(
        provider.select((progress) => progress.completed),
        (_, __) {
          completedFires += 1;
        },
      );
      addTearDown(completedSubscription.close);
      var fullFires = 0;
      final fullSubscription = harness.container
          .listen<ThumbnailBatchProgress>(provider, (_, __) {
            fullFires += 1;
          });
      addTearDown(fullSubscription.close);

      await harness.container
          .read(thumbnailBatchControllerProvider.notifier)
          .start();

      expect(statusFires, 2);
      expect(completedFires, 2);
      expect(fullFires, greaterThan(statusFires));
      expect(generator.requests, hasLength(2));
    },
  );

  testWidgets(
    'running dialog blocks dismissal and cancel settles as cancelled',
    (tester) async {
      final controller = _DialogTestController(
        const ThumbnailBatchProgress(
          status: ThumbnailBatchStatus.running,
          total: 2,
          completed: 0,
          generated: 0,
          cacheHits: 0,
          failed: 0,
        ),
      );
      final container = _stubContainer(controller);
      addTearDown(container.dispose);
      await _pumpStubDialog(tester, container);

      expect(find.text('Generating Thumbnails'), findsOneWidget);
      expect(find.text('0 of 2 processed'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('0 generated · 0 already cached · 0 failed'),
          findsOneWidget);
      expect(
        tester.widget<PopScope>(find.byType(PopScope)).canPop,
        isFalse,
      );

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(find.text('Cancelling…'), findsWidgets);
      expect(
        tester.widget<PopScope>(find.byType(PopScope)).canPop,
        isFalse,
      );
      final cancellingButton = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Cancelling…'),
      );
      expect(cancellingButton.enabled, isFalse);
      expect(
        container.read(thumbnailBatchControllerProvider).status,
        ThumbnailBatchStatus.cancelling,
      );

      controller.show(
        const ThumbnailBatchProgress(
          status: ThumbnailBatchStatus.cancelled,
          total: 2,
          completed: 0,
          generated: 0,
          cacheHits: 0,
          failed: 0,
        ),
      );
      await tester.pump();

      expect(find.text('Generation Cancelled'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
      expect(
        tester.widget<PopScope>(find.byType(PopScope)).canPop,
        isTrue,
      );
    },
  );

  testWidgets(
    'progress ticks update counts without changing the title',
    (tester) async {
      final controller = _DialogTestController(
        const ThumbnailBatchProgress(
          status: ThumbnailBatchStatus.running,
          total: 2,
          completed: 0,
          generated: 0,
          cacheHits: 0,
          failed: 0,
          currentName: 'first.jpg',
        ),
      );
      final container = _stubContainer(controller);
      addTearDown(container.dispose);
      await _pumpStubDialog(tester, container);
      expect(find.text('0 of 2 processed'), findsOneWidget);

      // A per-item tick changes only the focused count slices; the dialog
      // shell title stays on the running copy.
      controller.show(
        const ThumbnailBatchProgress(
          status: ThumbnailBatchStatus.running,
          total: 2,
          completed: 1,
          generated: 1,
          cacheHits: 0,
          failed: 0,
          currentName: 'second.jpg',
        ),
      );
      await tester.pump();

      expect(find.text('Generating Thumbnails'), findsOneWidget);
      expect(find.text('1 of 2 processed'), findsOneWidget);

      controller.show(
        const ThumbnailBatchProgress(
          status: ThumbnailBatchStatus.completed,
          total: 2,
          completed: 2,
          generated: 2,
          cacheHits: 0,
          failed: 0,
        ),
      );
      await tester.pump();

      expect(find.text('Thumbnails Ready'), findsOneWidget);
      expect(find.text('2 of 2 processed'), findsOneWidget);
      expect(find.text('2 generated · 0 already cached · 0 failed'),
          findsOneWidget);
      expect(
        tester.widget<PopScope>(find.byType(PopScope)).canPop,
        isTrue,
      );
    },
  );

  testWidgets('completed dialog shows summary and allows dismissal', (
    tester,
  ) async {
    final controller = _DialogTestController(
      const ThumbnailBatchProgress(
        status: ThumbnailBatchStatus.completed,
        total: 2,
        completed: 2,
        generated: 1,
        cacheHits: 1,
        failed: 0,
      ),
    );
    final container = _stubContainer(controller);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const ThumbnailBatchProgressDialog(),
                ),
                child: const Text('open dialog'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('open dialog'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Thumbnails Ready'), findsOneWidget);
    expect(find.text('2 of 2 processed'), findsOneWidget);
    expect(find.text('1 generated · 1 already cached · 0 failed'),
        findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(
      tester.widget<PopScope>(find.byType(PopScope)).canPop,
      isTrue,
    );
    expect(find.text('Close'), findsOneWidget);

    await tester.tap(find.text('Close'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Thumbnails Ready'), findsNothing);
  });
}
