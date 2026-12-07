import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/presentation/providers/directory_preview_catalog_invalidator.dart';
import 'package:media_fast_view/features/thumbnails/data/native_thumbnail_generator.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_disk_cache.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';
import 'package:media_fast_view/features/thumbnails/presentation/thumbnail_providers.dart';

class _RecordingGenerator implements ThumbnailGenerator {
  _RecordingGenerator(this.bytes);

  final Uint8List bytes;
  int calls = 0;
  final List<ThumbnailRequest> requests = <ThumbnailRequest>[];

  @override
  Future<NativeThumbnail> generate(
    ThumbnailRequest request, {
    required String requestId,
  }) async {
    calls += 1;
    requests.add(request);
    return NativeThumbnail(bytes: bytes, fileExtension: 'png');
  }

  @override
  Future<void> cancel(String requestId) async {}
}

MediaEntity _image() {
  return MediaEntity(
    id: 'image-1',
    path: '/Library/photos/img.jpg',
    name: 'img.jpg',
    type: MediaType.image,
    size: 42,
    lastModified: DateTime(2025),
    tagIds: const <String>[],
    directoryId: 'photos',
  );
}

ThumbnailRequest _request({
  required bool diskCacheEnabled,
  double? videoPositionFraction,
}) {
  return ThumbnailRequest.fromMedia(
    _image(),
    thumbnailSize: ThumbnailSize.small,
    diskCacheEnabled: diskCacheEnabled,
    videoPositionFraction: videoPositionFraction,
  );
}

Future<ProviderContainer> _createContainer(
  _RecordingGenerator generator,
) async {
  final cacheDir = await Directory.systemTemp.createTemp(
    'thumbnail-providers-test',
  );
  addTearDown(() => cacheDir.delete(recursive: true));
  final container = ProviderContainer(
    overrides: <Override>[
      thumbnailGeneratorProvider.overrideWithValue(generator),
      thumbnailDiskCacheProvider.overrideWithValue(
        ThumbnailDiskCache(directoryResolver: () async => cacheDir),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Holds a subscription so the autoDispose thumbnail family stays alive for
/// the whole load instead of cancelling when an unlistened read settles.
Future<ThumbnailResult> _loadThumbnail(
  ProviderContainer container,
  ThumbnailRequest request,
) {
  final subscription = container.listen<AsyncValue<ThumbnailResult>>(
    thumbnailProvider(request),
    (_, __) {},
  );
  addTearDown(subscription.close);
  return container.read(thumbnailProvider(request).future);
}

void main() {
  test('a cache miss invalidates only the source directory', () async {
    final generator = _RecordingGenerator(Uint8List.fromList(<int>[1, 2, 3]));
    final container = await _createContainer(generator);
    const directoryPath = '/Library/photos';
    const siblingPath = '/Library/other';

    int revisionOf(String path) {
      return container
          .read(directoryPreviewCatalogRevisionProvider)
          .revisionFor(path);
    }

    expect(revisionOf(directoryPath), 0);
    expect(
      container.read(directoryPreviewCatalogRevisionProvider).globalRevision,
      0,
    );

    final result = await _loadThumbnail(
      container,
      _request(diskCacheEnabled: true),
    );

    expect(result.isCacheHit, isFalse);
    expect(result.payload, isA<FileThumbnailPayload>());
    expect(generator.calls, 1);
    expect(revisionOf(directoryPath), 1);
    expect(revisionOf(siblingPath), 0);
    expect(
      container.read(directoryPreviewCatalogRevisionProvider).globalRevision,
      0,
    );
  });

  test('a cache hit leaves every catalog revision alone', () async {
    final generator = _RecordingGenerator(Uint8List.fromList(<int>[1, 2, 3]));
    final container = await _createContainer(generator);
    final request = _request(diskCacheEnabled: true);
    const directoryPath = '/Library/photos';

    int revisionOf(String path) {
      return container
          .read(directoryPreviewCatalogRevisionProvider)
          .revisionFor(path);
    }

    await _loadThumbnail(container, request);
    expect(generator.calls, 1);
    expect(revisionOf(directoryPath), 1);

    // Force a fresh load through the pipeline: the disk entry written above
    // must now resolve as a hit without generating or invalidating again.
    container.invalidate(thumbnailProvider);
    final hit = await _loadThumbnail(container, request);

    expect(hit.isCacheHit, isTrue);
    expect(hit.payload, isA<FileThumbnailPayload>());
    expect(generator.calls, 1);
    expect(revisionOf(directoryPath), 1);
    expect(
      container.read(directoryPreviewCatalogRevisionProvider).globalRevision,
      0,
    );
  });

  test('a memory-only miss skips catalog invalidation', () async {
    final generator = _RecordingGenerator(Uint8List.fromList(<int>[1, 2, 3]));
    final container = await _createContainer(generator);

    final result = await _loadThumbnail(
      container,
      _request(diskCacheEnabled: false),
    );

    expect(result.isCacheHit, isFalse);
    expect(result.payload, isA<MemoryThumbnailPayload>());
    expect(generator.calls, 1);
    expect(
      container
          .read(directoryPreviewCatalogRevisionProvider)
          .revisionFor('/Library/photos'),
      0,
    );
    expect(
      container.read(directoryPreviewCatalogRevisionProvider).globalRevision,
      0,
    );
  });

  test('the video position stays part of the cache fingerprint', () async {
    final generator = _RecordingGenerator(Uint8List.fromList(<int>[1, 2, 3]));
    final container = await _createContainer(generator);

    final first = await _loadThumbnail(
      container,
      _request(diskCacheEnabled: true, videoPositionFraction: 0.2),
    );
    final second = await _loadThumbnail(
      container,
      _request(diskCacheEnabled: true, videoPositionFraction: 0.8),
    );

    expect(first.isCacheHit, isFalse);
    expect(second.isCacheHit, isFalse);
    expect(generator.calls, 2);
    expect(
      container
          .read(directoryPreviewCatalogRevisionProvider)
          .revisionFor('/Library/photos'),
      2,
    );
  });
}
