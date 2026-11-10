import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';
import 'package:media_fast_view/features/thumbnails/presentation/file_thumbnail.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';
import 'package:media_fast_view/shared/providers/settings_providers.dart';

final Uint8List _transparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
  '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

MediaEntity _previewMedia() {
  return MediaEntity(
    id: 'preview-1',
    path: '/Library/photos/img.jpg',
    name: 'img.jpg',
    type: MediaType.image,
    size: 10,
    lastModified: DateTime(2025),
    tagIds: const <String>[],
    directoryId: 'photos',
    bookmarkData: 'resolved-bookmark',
  );
}

Widget _subject() {
  return const MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: 120,
        height: 80,
        child: FileThumbnail(
          path: '/Library/photos/img.jpg',
          bookmarkData: 'outer-bookmark',
          fit: BoxFit.contain,
          placeholderBuilder: _placeholder,
          errorBuilder: _error,
        ),
      ),
    ),
  );
}

Widget _placeholder(BuildContext context) {
  return const ColoredBox(key: Key('file-loading'), color: Colors.grey);
}

Widget _error(BuildContext context) {
  return const ColoredBox(key: Key('file-error'), color: Colors.red);
}

void main() {
  testWidgets('shows a placeholder while the preview media resolves', (
    tester,
  ) async {
    final preview = Completer<MediaEntity>();
    var thumbnailLoads = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
          previewImageMediaProvider.overrideWith((ref, query) {
            return preview.future;
          }),
          thumbnailProvider.overrideWith((ref, request) {
            thumbnailLoads += 1;
            return Future<ThumbnailResult>.error(StateError('unreached'));
          }),
        ],
        child: _subject(),
      ),
    );

    expect(find.byKey(const Key('file-loading')), findsOneWidget);
    expect(thumbnailLoads, 0);

    preview.complete(_previewMedia());
    await tester.pump();

    // The preview source resolved, so the inner thumbnail request starts and
    // the error fallback surfaces only after it fails.
    await tester.pump();
    expect(find.byKey(const Key('file-error')), findsOneWidget);
    expect(thumbnailLoads, 1);
  });

  testWidgets('renders the thumbnail for the resolved preview media', (
    tester,
  ) async {
    final thumbnail = Completer<ThumbnailResult>();
    PreviewImageMediaQuery? capturedQuery;
    ThumbnailRequest? capturedRequest;

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
          previewImageMediaProvider.overrideWith((ref, query) {
            capturedQuery = query;
            return Future.value(_previewMedia());
          }),
          thumbnailProvider.overrideWith((ref, request) {
            capturedRequest = request;
            return thumbnail.future;
          }),
        ],
        child: _subject(),
      ),
    );
    await tester.pump();

    expect(capturedQuery?.path, '/Library/photos/img.jpg');
    expect(capturedQuery?.bookmarkData, 'outer-bookmark');
    expect(capturedRequest?.path, '/Library/photos/img.jpg');
    expect(capturedRequest?.mediaType, MediaType.image);
    expect(find.byKey(const Key('file-loading')), findsOneWidget);

    thumbnail.complete(
      ThumbnailResult(
        payload: MemoryThumbnailPayload(_transparentPng),
        isCacheHit: false,
      ),
    );
    // The preview and thumbnail resolutions chain two async gaps, so the
    // decoded image lands one frame after the provider state updates.
    await tester.pump();
    await tester.pump();

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.fit, BoxFit.contain);
    expect(image.gaplessPlayback, isTrue);
    expect(find.byKey(const Key('file-loading')), findsNothing);
  });

  testWidgets('uses the error fallback when the preview media fails', (
    tester,
  ) async {
    var thumbnailLoads = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          thumbnailDiskCacheEnabledProvider.overrideWithValue(false),
          previewImageMediaProvider.overrideWith((ref, query) {
            return Future<MediaEntity>.error(StateError('stat failed'));
          }),
          thumbnailProvider.overrideWith((ref, request) {
            thumbnailLoads += 1;
            return Future<ThumbnailResult>.error(StateError('unreached'));
          }),
        ],
        child: _subject(),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('file-error')), findsOneWidget);
    expect(thumbnailLoads, 0);
  });
}
