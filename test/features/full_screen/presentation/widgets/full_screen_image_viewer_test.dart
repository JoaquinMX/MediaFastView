import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:media_fast_view/features/full_screen/presentation/widgets/full_screen_image_provider.dart';
import 'package:media_fast_view/features/full_screen/presentation/widgets/full_screen_image_viewer.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

import '../../support/full_screen_test_fakes.dart';

void main() {
  late Directory tempDir;

  // setUpAll runs in the real-async zone; a testWidgets setUp runs in the
  // FakeAsync zone where Directory.systemTemp.createTemp never completes.
  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('fs_image_viewer');
  });
  tearDownAll(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  setUp(() {
    addTearDown(() {
      imageCache.clear();
      imageCache.clearLiveImages();
    });
  });

  // Real file write: must run inside tester.runAsync, never directly in a
  // testWidgets body (FakeAsync zone).
  Future<MediaEntity> fileMedia(WidgetTester tester, String name) async {
    final file = await tester.runAsync(() => writeFixtureImage(tempDir, name));
    return MediaEntity(
      id: name,
      path: file!.path,
      name: name,
      type: MediaType.image,
      size: 10,
      lastModified: DateTime.utc(2026),
      tagIds: const <String>[],
      directoryId: 'dir-1',
    );
  }

  Future<int?> displayedWidth(
    WidgetTester tester,
    MediaEntity media, {
    double viewportWidth = 800,
    double devicePixelRatio = 2.0,
    int? cacheWidthOverride,
    double viewportHeight = 600,
  }) async {
    // Real FileImage decode runs here, so the pumps live in runAsync.
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: Size(viewportWidth, viewportHeight),
                devicePixelRatio: devicePixelRatio,
              ),
              child: SizedBox(
                width: viewportWidth,
                height: viewportHeight,
                child: FullScreenImageViewer(
                  media: media,
                  cacheWidthOverride: cacheWidthOverride,
                ),
              ),
            ),
          ),
        ),
      );
      await pumpRealSettle(tester);
    });
    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image;
    if (provider is ResizeImage) {
      return provider.width;
    }
    return null;
  }

  test('decode width follows viewport x DPR', () async {
    expect(
      fullScreenDecodeWidth(viewportWidth: 800, devicePixelRatio: 2.0),
      1600,
    );
    expect(
      fullScreenDecodeWidth(viewportWidth: 400, devicePixelRatio: 3.0),
      1200,
    );
    expect(
      fullScreenDecodeWidth(viewportWidth: 0, devicePixelRatio: 2.0),
      isNull,
    );
    expect(
      fullScreenDecodeWidth(viewportWidth: 100, devicePixelRatio: 0),
      isNull,
    );
    expect(
      fullScreenDecodeWidth(viewportWidth: -5, devicePixelRatio: 2.0),
      isNull,
    );
  });

  testWidgets('viewer bounds decode width by viewport and DPR', (tester) async {
    final media = await fileMedia(tester, 'a.png');

    expect(
      await displayedWidth(
        tester,
        media,
        viewportWidth: 800,
        devicePixelRatio: 2.0,
      ),
      1600,
    );
    await tester.pumpWidget(const SizedBox());
    imageCache.clear();
    imageCache.clearLiveImages();

    expect(
      await displayedWidth(
        tester,
        media,
        viewportWidth: 400,
        devicePixelRatio: 3.0,
      ),
      1200,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('display and precache share one image key', (tester) async {
    final media = await fileMedia(tester, 'key.png');
    const cacheWidth = 1600;

    final display = fullScreenImageProvider(media, cacheWidth: cacheWidth);
    final precache = fullScreenImageProvider(media, cacheWidth: cacheWidth);
    expect(display, isA<ResizeImage>());
    expect(display, equals(precache));

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 800,
              height: 600,
              child: FullScreenImageViewer(
                media: media,
                cacheWidthOverride: cacheWidth,
              ),
            ),
          ),
        ),
      );
      await pumpRealSettle(tester);
    });
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, equals(display));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('warm navigation reuses the identical provider', (tester) async {
    final first = await fileMedia(tester, 'warm-a.png');
    final second = await fileMedia(tester, 'warm-b.png');
    const cacheWidth = 1200;

    Widget viewerFor(MediaEntity media) {
      return MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 600,
            child: FullScreenImageViewer(
              media: media,
              cacheWidthOverride: cacheWidth,
            ),
          ),
        ),
      );
    }

    await tester.runAsync(() async {
      await tester.pumpWidget(viewerFor(first));
      await pumpRealSettle(tester);
    });
    final firstProvider = tester.widget<Image>(find.byType(Image)).image;

    await tester.runAsync(() async {
      await tester.pumpWidget(viewerFor(second));
      await pumpRealSettle(tester);
      await tester.pumpWidget(viewerFor(first));
      await pumpRealSettle(tester);
    });
    final warmProvider = tester.widget<Image>(find.byType(Image)).image;

    expect(warmProvider, equals(firstProvider));
    expect(
      fullScreenImageProvider(first, cacheWidth: cacheWidth),
      equals(firstProvider),
    );

    await tester.pumpWidget(const SizedBox());
  });

  test('neighbor filtering keeps images, drops the rest', () {
    final imageA = testMedia(id: 'a');
    final video = testMedia(id: 'v', type: MediaType.video);
    final imageC = testMedia(id: 'c');
    final list = [imageA, video, imageC];

    expect(
      resolveFullScreenNeighbor(mediaList: list, currentIndex: 0, offset: 1),
      isNull,
    );
    expect(
      resolveFullScreenNeighbor(mediaList: list, currentIndex: 2, offset: -1),
      isNull,
    );
    expect(
      resolveFullScreenNeighbor(
        mediaList: list,
        currentIndex: 1,
        offset: -1,
      )?.id,
      'a',
    );
    expect(
      resolveFullScreenNeighbor(
        mediaList: list,
        currentIndex: 1,
        offset: 1,
      )?.id,
      'c',
    );
    expect(
      resolveFullScreenNeighbor(mediaList: list, currentIndex: 0, offset: -1),
      isNull,
    );
    expect(
      resolveFullScreenNeighbor(mediaList: list, currentIndex: 2, offset: 1),
      isNull,
    );
    expect(isFullScreenImagePrecachable(imageA), isTrue);
    expect(isFullScreenImagePrecachable(video), isFalse);
  });

  test('neighbor getter is preferred, throws fall back to the list', () {
    final imageA = testMedia(id: 'a');
    final imageB = testMedia(id: 'b');
    final list = [imageA, imageB];

    MediaEntity? videoGetter(int offset) =>
        testMedia(id: 'v', type: MediaType.video);
    expect(
      resolveFullScreenNeighbor(
        mediaList: list,
        currentIndex: 0,
        offset: 1,
        neighborGetter: videoGetter,
      ),
      isNull,
    );

    MediaEntity? throwingGetter(int offset) => throw StateError('gone');
    expect(
      resolveFullScreenNeighbor(
        mediaList: list,
        currentIndex: 0,
        offset: 1,
        neighborGetter: throwingGetter,
      )?.id,
      'b',
    );
  });

  testWidgets('missing file shows the error surface, unmount is safe', (
    tester,
  ) async {
    final missing = MediaEntity(
      id: 'missing',
      path: '${tempDir.path}/does-not-exist.png',
      name: 'does-not-exist.png',
      type: MediaType.image,
      size: 0,
      lastModified: DateTime.utc(2026),
      tagIds: const <String>[],
      directoryId: 'dir-1',
    );

    // The load failure itself is real async IO: the pumps must run in
    // runAsync with real delays (pumpRealSettle) or the error future never
    // delivers and no error surface appears.
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: FullScreenImageViewer(media: missing),
            ),
          ),
        ),
      );
      await pumpRealSettle(tester);
    });

    expect(find.text('Failed to load image'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    final present = await fileMedia(tester, 'unmount.png');
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 400,
              child: FullScreenImageViewer(media: present),
            ),
          ),
        ),
      );
      await pumpRealSettle(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}
