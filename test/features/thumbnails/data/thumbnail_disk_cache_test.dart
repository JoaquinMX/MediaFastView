import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_disk_cache.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';

ThumbnailRequest _request({
  String path = '/library/a.jpg',
  int size = 10,
  DateTime? modified,
  ThumbnailSize thumbnailSize = ThumbnailSize.medium,
  MediaType mediaType = MediaType.image,
  double? videoPositionFraction,
}) {
  return ThumbnailRequest(
    path: path,
    mediaType: mediaType,
    sourceSize: size,
    sourceLastModified: modified ?? DateTime.utc(2025),
    thumbnailSize: thumbnailSize,
    diskCacheEnabled: true,
    videoPositionFraction: videoPositionFraction,
  );
}

void main() {
  late Directory temporaryDirectory;
  late ThumbnailDiskCache cache;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'media-fast-view-thumbnail-cache-',
    );
    cache = ThumbnailDiskCache(
      directoryResolver: () async => temporaryDirectory,
      maximumBytes: 100,
    );
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('cache key changes with every source invalidation field', () {
    final original = _request();

    expect(cache.keyFor(_request()), cache.keyFor(original));
    expect(
      cache.keyFor(_request(path: '/library/b.jpg')),
      isNot(cache.keyFor(original)),
    );
    expect(cache.keyFor(_request(size: 11)), isNot(cache.keyFor(original)));
    expect(
      cache.keyFor(_request(modified: DateTime.utc(2025, 2))),
      isNot(cache.keyFor(original)),
    );
    expect(
      cache.keyFor(_request(thumbnailSize: ThumbnailSize.large)),
      isNot(cache.keyFor(original)),
    );
    expect(
      cache.keyFor(
        _request(mediaType: MediaType.video, videoPositionFraction: 0.3),
      ),
      isNot(
        cache.keyFor(
          _request(mediaType: MediaType.video, videoPositionFraction: 0.5),
        ),
      ),
    );
  });

  test('writes, reads, reports, invalidates, and clears entries', () async {
    final request = _request();

    expect(await cache.read(request), isNull);
    final written = await cache.write(request, List<int>.filled(40, 1));

    expect(await written.exists(), isTrue);
    expect((await cache.read(request))?.path, written.path);
    expect(await cache.sizeInBytes(), 40);

    await cache.invalidate(request);
    expect(await cache.read(request), isNull);

    await cache.write(request, List<int>.filled(40, 1));
    await cache.clear();
    expect(await cache.sizeInBytes(), 0);
  });

  test(
    'trim removes oldest entries until the cache is below its target',
    () async {
      final firstRequest = _request(path: '/library/first.jpg');
      final secondRequest = _request(path: '/library/second.jpg');
      final first = await cache.write(firstRequest, List<int>.filled(80, 1));
      final second = await cache.write(secondRequest, List<int>.filled(80, 2));
      await first.setLastModified(DateTime.utc(2024));
      await second.setLastModified(DateTime.utc(2025));

      await cache.trim();

      expect(await cache.read(firstRequest), isNull);
      expect(await cache.read(secondRequest), isNotNull);
      expect(await cache.sizeInBytes(), lessThanOrEqualTo(100));
    },
  );

  test('reuses one successful directory resolution', () async {
    var resolutions = 0;
    final resolvingCache = ThumbnailDiskCache(
      directoryResolver: () async {
        resolutions += 1;
        return temporaryDirectory;
      },
      maximumBytes: 100,
    );
    final request = _request();

    await resolvingCache.write(request, List<int>.filled(40, 1));
    expect(await resolvingCache.read(request), isNotNull);
    expect(await resolvingCache.sizeInBytes(), 40);
    await resolvingCache.trim();

    expect(resolutions, 1);
  });

  test('retries directory resolution after a failure', () async {
    var resolutions = 0;
    final flakyCache = ThumbnailDiskCache(
      directoryResolver: () async {
        resolutions += 1;
        if (resolutions == 1) {
          throw const FileSystemException('cache unavailable');
        }
        return temporaryDirectory;
      },
      maximumBytes: 100,
    );
    final request = _request();

    await expectLater(flakyCache.read(request), throwsA(isA<Exception>()));

    final written = await flakyCache.write(request, List<int>.filled(40, 1));
    expect(await written.exists(), isTrue);
    expect((await flakyCache.read(request))?.path, written.path);
    expect(resolutions, 2);
  });

  test('clear tolerates a missing directory and storage is recreated', () async {
    final request = _request();
    await cache.write(request, List<int>.filled(40, 1));

    await cache.clear();
    expect(await cache.sizeInBytes(), 0);

    // Deleting twice must not fail: the storage is already gone.
    await cache.clear();

    final rewritten = await cache.write(request, List<int>.filled(40, 2));
    expect(await rewritten.exists(), isTrue);
    expect((await cache.read(request))?.path, rewritten.path);
  });

  test('trim removes abandoned temp files but keeps real entries', () async {
    final request = _request();
    final written = await cache.write(request, List<int>.filled(40, 1));
    final shard = written.parent;
    final abandoned = File('${shard.path}/abandoned.123.tmp');
    await abandoned.writeAsBytes(List<int>.filled(10, 9));

    await cache.trim();

    expect(await abandoned.exists(), isFalse);
    expect((await cache.read(request))?.path, written.path);
  });

  test('concurrent trims join instead of scanning simultaneously', () async {
    final firstRequest = _request(path: '/library/first.jpg');
    final secondRequest = _request(path: '/library/second.jpg');
    final first = await cache.write(firstRequest, List<int>.filled(80, 1));
    final second = await cache.write(secondRequest, List<int>.filled(80, 2));
    await first.setLastModified(DateTime.utc(2024));
    await second.setLastModified(DateTime.utc(2025));

    await Future.wait(<Future<void>>[cache.trim(), cache.trim()]);

    expect(await cache.read(firstRequest), isNull);
    expect(await cache.read(secondRequest), isNotNull);
    expect(await cache.sizeInBytes(), lessThanOrEqualTo(100));
  });

  test('concurrent writes survive concurrent trims without losing data',
      () async {
    final roomyCache = ThumbnailDiskCache(
      directoryResolver: () async => temporaryDirectory,
      maximumBytes: 1024 * 1024,
    );
    final requests = <ThumbnailRequest>[
      for (var i = 0; i < 30; i++) _request(path: '/library/stress-$i.jpg'),
    ];

    final writes = <Future<File>>[
      for (var i = 0; i < requests.length; i++)
        roomyCache.write(requests[i], List<int>.filled(64, i % 256)),
    ];
    final trims = <Future<void>>[
      for (var i = 0; i < 5; i++) roomyCache.trim(),
    ];
    final written = await Future.wait(writes);
    await Future.wait(trims);

    expect(written, hasLength(requests.length));
    for (var i = 0; i < requests.length; i++) {
      final entry = await roomyCache.read(requests[i]);
      expect(entry, isNotNull, reason: 'missing ${requests[i].path}');
      expect(entry!.path, written[i].path);
      expect(await entry.length(), 64);
    }
  });
}
