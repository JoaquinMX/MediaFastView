import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_cover_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_cover_repository.dart';
import 'package:media_fast_view/features/media_library/presentation/models/directory_preview.dart';
import 'package:media_fast_view/features/media_library/presentation/providers/directory_cover_controller.dart';
import 'package:media_fast_view/features/media_library/presentation/providers/directory_preview_providers.dart';
import 'package:media_fast_view/features/media_library/presentation/widgets/directory_thumbnail.dart';
import 'package:media_fast_view/features/thumbnails/presentation/file_thumbnail.dart';
import 'package:media_fast_view/features/thumbnails/presentation/media_thumbnail.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/active_profile_provider.dart';
import 'package:media_fast_view/shared/providers/repository_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';
import 'package:visibility_detector/visibility_detector.dart';

class _RecordingCoverRepository implements DirectoryCoverRepository {
  _RecordingCoverRepository([this.cover]);

  final removedPaths = <String>[];
  DirectoryCoverEntity? cover;

  @override
  Future<void> removeCover(String directoryPath) async {
    removedPaths.add(directoryPath);
    cover = null;
  }

  @override
  Future<void> clearCovers() async {}

  @override
  Future<DirectoryCoverEntity?> getCover(String directoryPath) async => cover;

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
  Future<void> removeCoverForSource(String sourcePath) async {}

  @override
  Future<void> removeCoversUnder(String directoryPath) async {}

  @override
  Future<void> saveCover(DirectoryCoverEntity cover) async {
    this.cover = cover;
  }
}

/// Cover repository whose save blocks on a gate so the controller's loading
/// transition can be held pending while rebuild behavior is asserted.
class _BlockingCoverRepository implements DirectoryCoverRepository {
  _BlockingCoverRepository(this.saveGate);

  final Completer<void> saveGate;
  DirectoryCoverEntity? cover;
  int saveCalls = 0;

  @override
  Future<void> saveCover(DirectoryCoverEntity cover) async {
    saveCalls++;
    await saveGate.future;
    this.cover = cover;
  }

  @override
  Future<void> removeCover(String directoryPath) async {
    cover = null;
  }

  @override
  Future<void> clearCovers() async {
    cover = null;
  }

  @override
  Future<DirectoryCoverEntity?> getCover(String directoryPath) async => cover;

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
  Future<void> removeCoverForSource(String sourcePath) async {}

  @override
  Future<void> removeCoversUnder(String directoryPath) async {}
}

DirectoryImagePreview _image(int index) {
  return DirectoryImagePreview(sourcePath: '/library/folder/$index.jpg');
}

DirectoryCustomPreview _customPreview() {
  return DirectoryCustomPreview(
    media: MediaEntity(
      id: 'cover',
      path: '/library/folder/cover.jpg',
      name: 'cover.jpg',
      type: MediaType.image,
      size: 1,
      lastModified: DateTime(2025),
      tagIds: const <String>[],
      directoryId: 'folder',
    ),
  );
}

Widget _subject(
  DirectoryPreviewCatalog catalog, {
  DirectoryCoverRepository? repository,
  double width = 120,
  double height = 80,
  bool failPreviewMedia = false,
}) {
  return ProviderScope(
    overrides: <Override>[
      directoryPreviewCatalogProvider.overrideWith((ref, query) => catalog),
      directoryCoverRepositoryProvider.overrideWithValue(
        repository ?? _RecordingCoverRepository(),
      ),
      if (failPreviewMedia)
        previewImageMediaProvider.overrideWith(
          (ref, path) => throw StateError('Preview image unavailable'),
        ),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: width,
          height: height,
          child: DirectoryThumbnail(
            directoryPath: '/library/folder',
            placeholderBuilder: (_) => const ColoredBox(
              key: Key('directory-preview-loading'),
              color: Colors.grey,
            ),
            emptyBuilder: (_) => const ColoredBox(
              key: Key('directory-preview-empty'),
              color: Colors.blue,
            ),
            errorBuilder: (_) => const ColoredBox(
              key: Key('directory-preview-error'),
              color: Colors.red,
            ),
          ),
        ),
      ),
    ),
  );
}

Finder _tile(int index) =>
    find.byKey(Key('directory-preview-collage-tile-$index'));

void main() {
  setUp(() {
    final previousInterval =
        VisibilityDetectorController.instance.updateInterval;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    addTearDown(
      () => VisibilityDetectorController.instance.updateInterval =
          previousInterval,
    );
  });
  testWidgets(
    'renders cached video thumbnails directly in an automatic collage',
    (tester) async {
      const thumbnailPath = '/cache/video.jpg';
      await tester.pumpWidget(
        _subject(
          const DirectoryPreviewCatalog(
            previews: <DirectoryPreview>[
              DirectoryVideoPreview(
                sourcePath: '/library/folder/video.mp4',
                thumbnailPath: thumbnailPath,
              ),
            ],
          ),
        ),
      );

      final image = tester.widget<Image>(find.byType(Image));
      final resizeImage = image.image as ResizeImage;
      expect((resizeImage.imageProvider as FileImage).file.path, thumbnailPath);
      // A 120x80 tile at the default test pixel ratio (3.0) maps to 360
      // physical pixels, so it decodes at the shared medium quantum rather
      // than at full resolution.
      expect(resizeImage.width, 512);
      expect(resizeImage.height, 512);
      expect(find.byType(FileThumbnail), findsNothing);
      expect(find.byKey(DirectoryPreviewCollage.collageKey), findsOneWidget);
    },
  );

  testWidgets('delegates automatic image previews to the lazy file thumbnail', (
    tester,
  ) async {
    await tester.pumpWidget(
      _subject(
        const DirectoryPreviewCatalog(
          previews: <DirectoryPreview>[
            DirectoryImagePreview(sourcePath: '/library/folder/cover.jpg'),
          ],
        ),
      ),
    );

    expect(find.byType(FileThumbnail), findsOneWidget);
    expect(find.byKey(DirectoryPreviewCollage.collageKey), findsOneWidget);
  });

  testWidgets('uses the collage renderer for a custom cover at rest', (
    tester,
  ) async {
    await tester.pumpWidget(
      _subject(
        DirectoryPreviewCatalog(
          previews: <DirectoryPreview>[_customPreview(), _image(1)],
        ),
      ),
    );

    expect(find.byType(MediaThumbnail), findsOneWidget);
    expect(find.byKey(DirectoryPreviewCollage.collageKey), findsOneWidget);
    expect(_tile(0), findsOneWidget);
  });

  testWidgets('uses the empty fallback when no preview is available', (
    tester,
  ) async {
    await tester.pumpWidget(
      _subject(const DirectoryPreviewCatalog(previews: <DirectoryPreview>[])),
    );

    expect(find.byKey(const Key('directory-preview-empty')), findsOneWidget);
  });

  testWidgets('keeps an individual collage failure inside its neutral cell', (
    tester,
  ) async {
    await tester.pumpWidget(
      _subject(
        const DirectoryPreviewCatalog(
          previews: <DirectoryPreview>[
            DirectoryImagePreview(sourcePath: '/missing/automatic.jpg'),
          ],
        ),
        failPreviewMedia: true,
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const Key('directory-preview-collage-failure-0')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('directory-preview-empty')), findsNothing);
  });

  testWidgets('clears a missing custom cover after rendering its fallback', (
    tester,
  ) async {
    final repository = _RecordingCoverRepository(
      DirectoryCoverEntity.images(
        directoryPath: '/library/folder',
        sourceFileNames: <String>['missing.jpg'],
        updatedAt: DateTime(2025),
      ),
    );
    await tester.pumpWidget(
      _subject(
        const DirectoryPreviewCatalog(
          previews: <DirectoryPreview>[
            DirectoryImagePreview(sourcePath: '/library/folder/automatic.jpg'),
          ],
          missingCustomCoverFileNames: <String>['missing.jpg'],
        ),
        repository: repository,
      ),
    );
    await tester.pumpAndSettle();

    expect(repository.removedPaths, <String>['/library/folder']);
  });

  testWidgets('keeps valid custom tiles while reconciling a missing one', (
    tester,
  ) async {
    final repository = _RecordingCoverRepository(
      DirectoryCoverEntity.images(
        directoryPath: '/library/folder',
        sourceFileNames: <String>['cover.jpg', 'missing.jpg'],
        updatedAt: DateTime(2025),
      ),
    );
    await tester.pumpWidget(
      _subject(
        DirectoryPreviewCatalog(
          previews: <DirectoryPreview>[_customPreview(), _image(1)],
          missingCustomCoverFileNames: const <String>['missing.jpg'],
        ),
        repository: repository,
      ),
    );
    await tester.pumpAndSettle();

    expect(repository.cover?.sourceFileNames, <String>['cover.jpg']);
    expect(find.byType(MediaThumbnail), findsOneWidget);
  });

  group('cached video decode sizing', () {
    test('quantizes constraints-times-DPR to the shared thumbnail quanta', () {
      // 120 logical pixels at 1x DPR fall into the small quantum.
      expect(
        DirectoryPreviewTile.decodeDimensionForConstraints(
          const BoxConstraints.tightFor(width: 120, height: 80),
          1.0,
        ),
        256,
      );
      // 400 logical pixels at 2x DPR exceed the medium quantum.
      expect(
        DirectoryPreviewTile.decodeDimensionForConstraints(
          const BoxConstraints.tightFor(width: 400, height: 300),
          2.0,
        ),
        1024,
      );
      // Unbounded constraints fall back to a finite default tile.
      expect(
        DirectoryPreviewTile.decodeDimensionForConstraints(
          const BoxConstraints(),
          1.0,
        ),
        512,
      );
    });

    test('caps DPR and physical pixels at sane bounds', () {
      // An extreme pixel ratio is capped before quantization.
      expect(
        DirectoryPreviewTile.decodeDimensionForConstraints(
          const BoxConstraints.tightFor(width: 100, height: 100),
          10.0,
        ),
        512,
      );
      // A huge surface never decodes beyond the large quantum.
      expect(
        DirectoryPreviewTile.decodeDimensionForConstraints(
          const BoxConstraints.tightFor(width: 2000, height: 2000),
          3.0,
        ),
        1024,
      );
    });

    testWidgets('uses the quantized decode size for the rendered tile', (
      tester,
    ) async {
      await tester.pumpWidget(
        _subject(
          const DirectoryPreviewCatalog(
            previews: <DirectoryPreview>[
              DirectoryVideoPreview(
                sourcePath: '/library/folder/video.mp4',
                thumbnailPath: '/cache/video.jpg',
              ),
            ],
          ),
          width: 600,
          height: 500,
        ),
      );

      final image = tester.widget<Image>(find.byType(Image));
      final resizeImage = image.image as ResizeImage;
      expect(resizeImage.width, 1024);
      expect(resizeImage.height, 1024);
    });
  });
  group('custom collage layouts', () {
    for (var count = 1; count <= 4; count += 1) {
      testWidgets('renders $count selected image tiles', (tester) async {
        await tester.pumpWidget(
          _subject(
            DirectoryPreviewCatalog(
              previews: <DirectoryPreview>[
                for (var index = 0; index < count; index += 1)
                  DirectoryCustomPreview(
                    media: MediaEntity(
                      id: '$index',
                      path: '/library/folder/$index.jpg',
                      name: '$index.jpg',
                      type: MediaType.image,
                      size: 1,
                      lastModified: DateTime(2025),
                      tagIds: const <String>[],
                      directoryId: 'folder',
                    ),
                  ),
                _image(99),
              ],
            ),
          ),
        );

        expect(find.byType(MediaThumbnail), findsNWidgets(count));
        expect(_tile(count - 1), findsOneWidget);
        expect(_tile(count), findsNothing);
      });
    }
  });

  group('automatic collage layouts', () {
    testWidgets('one preview fills the frame', (tester) async {
      await tester.pumpWidget(
        _subject(
          DirectoryPreviewCatalog(previews: <DirectoryPreview>[_image(0)]),
          width: 120,
          height: 100,
        ),
      );

      final collage = tester.getRect(
        find.byKey(DirectoryPreviewCollage.collageKey),
      );
      expect(tester.getRect(_tile(0)), collage);
    });

    testWidgets('two previews split the frame evenly', (tester) async {
      await tester.pumpWidget(
        _subject(
          DirectoryPreviewCatalog(
            previews: <DirectoryPreview>[_image(0), _image(1)],
          ),
          width: 120,
          height: 100,
        ),
      );

      final first = tester.getRect(_tile(0));
      final second = tester.getRect(_tile(1));
      expect(first.width, closeTo(second.width, 0.1));
      expect(first.height, closeTo(second.height, 0.1));
      expect(second.left, greaterThan(first.left));
    });

    testWidgets('three previews reserve a large left tile', (tester) async {
      await tester.pumpWidget(
        _subject(
          DirectoryPreviewCatalog(
            previews: <DirectoryPreview>[_image(0), _image(1), _image(2)],
          ),
          width: 120,
          height: 100,
        ),
      );

      final left = tester.getRect(_tile(0));
      final topRight = tester.getRect(_tile(1));
      final bottomRight = tester.getRect(_tile(2));
      expect(left.width, greaterThan(topRight.width));
      expect(left.height, greaterThan(topRight.height));
      expect(bottomRight.top, greaterThan(topRight.top));
      expect(bottomRight.left, closeTo(topRight.left, 0.1));
    });

    testWidgets('four previews form quadrants', (tester) async {
      await tester.pumpWidget(
        _subject(
          DirectoryPreviewCatalog(
            previews: <DirectoryPreview>[
              _image(0),
              _image(1),
              _image(2),
              _image(3),
            ],
          ),
          width: 120,
          height: 100,
        ),
      );

      final topLeft = tester.getRect(_tile(0));
      final topRight = tester.getRect(_tile(1));
      final bottomLeft = tester.getRect(_tile(2));
      final bottomRight = tester.getRect(_tile(3));
      expect(topLeft.width, closeTo(topRight.width, 0.1));
      expect(topLeft.height, closeTo(bottomLeft.height, 0.1));
      expect(topRight.left, greaterThan(topLeft.left));
      expect(bottomLeft.top, greaterThan(topLeft.top));
      expect(bottomRight.left, closeTo(topRight.left, 0.1));
      expect(bottomRight.top, closeTo(bottomLeft.top, 0.1));
    });
  });

  testWidgets(
    'cover loading does not rebuild catalog while completion renders via invalidation',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('dir-thumb-pending-'),
      ))!;
      addTearDown(() async {
        await tester.runAsync(() => directory.delete(recursive: true));
      });
      const pngBase64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
      final pngBytes = base64Decode(pngBase64);
      await tester.runAsync(() async {
        await File('${directory.path}/a.png').writeAsBytes(pngBytes);
        await File('${directory.path}/b.png').writeAsBytes(pngBytes);
      });

      final saveGate = Completer<void>();
      final repository = _BlockingCoverRepository(saveGate);
      final container = ProviderContainer(
        overrides: <Override>[
          activeProfileIdProvider.overrideWith(
            () => ActiveProfileIdNotifier('test-profile'),
          ),
          thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
          thumbnailLibraryDirectoriesProvider.overrideWith(
            (ref) async => const [],
          ),
          directoryCoverRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final queryPath = directory.path;

      Widget buildSubject() => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 120,
              height: 80,
              child: DirectoryThumbnail(
                directoryPath: queryPath,
                placeholderBuilder: (_) => const ColoredBox(
                  key: Key('directory-preview-loading'),
                  color: Colors.grey,
                ),
                emptyBuilder: (_) => const ColoredBox(
                  key: Key('directory-preview-empty'),
                  color: Colors.blue,
                ),
                errorBuilder: (_) => const ColoredBox(
                  key: Key('directory-preview-error'),
                  color: Colors.red,
                ),
              ),
            ),
          ),
        ),
      );

      // Real filesystem scan for the initial automatic catalog: the widget
      // must be pumped inside runAsync so real directory IO completes in
      // real time, then pumped to flush the resolved catalog.
      await tester.runAsync(() async {
        await tester.pumpWidget(buildSubject());
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        final settled = container.read(
          directoryPreviewCatalogProvider(
            DirectoryPreviewCatalogQuery(directoryPath: queryPath),
          ),
        );
        if (settled is AsyncData<DirectoryPreviewCatalog>) break;
      }

      // Automatic collage at rest: no custom cover yet.
      expect(find.byKey(DirectoryPreviewCollage.collageKey), findsOneWidget);
      expect(find.byType(FileThumbnail), findsWidgets);
      expect(find.byType(MediaThumbnail), findsNothing);
      final carouselBefore = tester.widget(
        find.byKey(DirectoryPreviewCarousel.carouselKey),
      );
      final carouselElementBefore = tester.element(
        find.byKey(DirectoryPreviewCarousel.carouselKey),
      );
      final collageBefore = tester.widget(
        find.byKey(DirectoryPreviewCollage.collageKey),
      );
      final controllerBefore = container.read(
        directoryCoverControllerProvider(queryPath).notifier,
      );

      // Hold a real cover mutation pending: the controller is loading while
      // the catalog still resolves the old automatic previews.
      final coverMedia = MediaEntity(
        id: 'cover-a',
        path: '${directory.path}/a.png',
        name: 'a.png',
        type: MediaType.image,
        size: pngBytes.length,
        lastModified: DateTime(2025),
        tagIds: const <String>[],
        directoryId: 'folder',
      );
      // Initiate the mutation inside runAsync so every follow-up (save,
      // invalidation, rescan) stays in the real zone where directory IO
      // completes; fake-async pumps only flush the settled states.
      late final Future<void> pending;
      await tester.runAsync(() async {
        pending = container
            .read(directoryCoverControllerProvider(queryPath).notifier)
            .setCover(coverMedia);
      });
      await tester.pump();
      expect(
        container.read(directoryCoverControllerProvider(queryPath)),
        isA<AsyncLoading>(),
      );

      // Loading-state transition must not rebuild the thumbnail catalog or
      // carousel: same carousel/collage widgets and elements, same automatic
      // previews, no custom-cover widget.
      expect(find.byKey(DirectoryPreviewCollage.collageKey), findsOneWidget);
      expect(find.byType(FileThumbnail), findsWidgets);
      expect(find.byType(MediaThumbnail), findsNothing);
      expect(
        identical(
          carouselBefore,
          tester.widget(find.byKey(DirectoryPreviewCarousel.carouselKey)),
        ),
        isTrue,
      );
      expect(
        identical(
          carouselElementBefore,
          tester.element(find.byKey(DirectoryPreviewCarousel.carouselKey)),
        ),
        isTrue,
      );
      expect(
        identical(
          collageBefore,
          tester.widget(find.byKey(DirectoryPreviewCollage.collageKey)),
        ),
        isTrue,
      );
      expect(repository.saveCalls, 1);

      // Completion renders the changed cover via invalidation, and the
      // controller lifetime is retained through completion. The rescan's
      // real IO must also settle inside runAsync before fake-async pumps.
      await tester.runAsync(() async {
        saveGate.complete();
        await pending;
        await container.read(
          directoryPreviewCatalogProvider(
            DirectoryPreviewCatalogQuery(directoryPath: queryPath),
          ).future,
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        container.read(directoryCoverControllerProvider(queryPath)),
        isA<AsyncData>(),
      );
      expect(find.byType(MediaThumbnail), findsOneWidget);
      expect(
        identical(
          controllerBefore,
          container.read(directoryCoverControllerProvider(queryPath).notifier),
        ),
        isTrue,
      );
      // Let the catalog keep-alive dispose timer fire so no fake-async timer
      // is pending at teardown: unmount first, then settle past its delay.
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(Container());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    },
  );
}
