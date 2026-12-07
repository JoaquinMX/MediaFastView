import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_disk_cache.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';
import 'package:path/path.dart' as p;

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

  test(
    'clear tolerates a missing directory and storage is recreated',
    () async {
      final request = _request();
      await cache.write(request, List<int>.filled(40, 1));

      await cache.clear();
      expect(await cache.sizeInBytes(), 0);

      // Deleting twice must not fail: the storage is already gone.
      await cache.clear();

      final rewritten = await cache.write(request, List<int>.filled(40, 2));
      expect(await rewritten.exists(), isTrue);
      expect((await cache.read(request))?.path, rewritten.path);
    },
  );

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

  test('concurrent trims share a single follow-up scan', () async {
    final firstRequest = _request(path: '/library/first.jpg');
    final secondRequest = _request(path: '/library/second.jpg');
    final first = await cache.write(firstRequest, List<int>.filled(80, 1));
    final second = await cache.write(secondRequest, List<int>.filled(80, 2));
    await first.setLastModified(DateTime.utc(2024));
    await second.setLastModified(DateTime.utc(2025));
    final scansBefore = cache.trimScanCount;

    // Issued synchronously so every caller joins the in-flight scan instead
    // of running sequentially.
    final trims = <Future<void>>[for (var i = 0; i < 10; i++) cache.trim()];
    await Future.wait(trims);

    // One initial scan plus a single shared follow-up: not one scan per
    // caller.
    expect(cache.trimScanCount - scansBefore, 2);
    expect(await cache.read(firstRequest), isNull);
    expect(await cache.read(secondRequest), isNotNull);
    expect(await cache.sizeInBytes(), lessThanOrEqualTo(100));

    // A lone trim afterwards runs exactly one more scan.
    await cache.trim();
    expect(cache.trimScanCount - scansBefore, 3);
  });

  test('clear resets the memoized cache directory', () async {
    final firstRoot = await Directory.systemTemp.createTemp(
      'media-fast-view-thumbnail-cache-a-',
    );
    addTearDown(() async {
      if (await firstRoot.exists()) {
        await firstRoot.delete(recursive: true);
      }
    });
    final secondRoot = await Directory.systemTemp.createTemp(
      'media-fast-view-thumbnail-cache-b-',
    );
    addTearDown(() async {
      if (await secondRoot.exists()) {
        await secondRoot.delete(recursive: true);
      }
    });
    Directory currentRoot = firstRoot;
    final movableCache = ThumbnailDiskCache(
      directoryResolver: () async => currentRoot,
      maximumBytes: 100,
    );

    await movableCache.write(
      _request(path: '/library/first.jpg'),
      List<int>.filled(40, 1),
    );

    // Move the cache root, then clear: the memo must be dropped so later
    // work resolves under the new root instead of the deleted old one.
    currentRoot = secondRoot;
    await movableCache.clear();

    final movedRequest = _request(path: '/library/moved.jpg');
    final key = movableCache.keyFor(movedRequest);
    final written = await movableCache.write(
      movedRequest,
      List<int>.filled(40, 2),
    );
    expect(await movableCache.read(movedRequest), isNotNull);
    // The entry landed under the new root ...
    expect(
      written.path,
      p.join(
        secondRoot.path,
        'thumbnails',
        'v1',
        key.substring(0, 2),
        '$key.jpg',
      ),
    );
    // ... and the deleted old root was not recreated by the post-clear write.
    expect(
      await Directory(p.join(firstRoot.path, 'thumbnails', 'v1')).exists(),
      isFalse,
    );
  });

  test(
    'write fails loudly instead of following a pre-planted temp path',
    () async {
      final request = _request();
      final key = cache.keyFor(request);
      final shard = Directory(
        p.join(
          temporaryDirectory.path,
          'thumbnails',
          'v1',
          key.substring(0, 2),
        ),
      );
      await shard.create(recursive: true);

      // The first candidate temp name the write will try.
      final planted = Link(p.join(shard.path, '.$key.$pid.0.tmp'));
      final outside = File(p.join(temporaryDirectory.path, 'outside.bin'));
      const sentinel = <int>[9, 9, 9, 9];
      await outside.writeAsBytes(sentinel);
      await planted.create(outside.path);

      final written = await cache.write(request, List<int>.filled(40, 3));

      // The planted path was never followed: the outside file is untouched,
      // the link itself survived, and the entry holds the new bytes.
      expect(await outside.readAsBytes(), sentinel);
      expect(FileSystemEntity.isLinkSync(planted.path), isTrue);
      expect(await written.exists(), isTrue);
      expect(await written.length(), 40);
      expect((await cache.read(request))?.path, written.path);
    },
  );

  test(
    'trim records delete failures instead of silently losing quota',
    () async {
      final tinyCache = ThumbnailDiskCache(
        directoryResolver: () async => temporaryDirectory,
        maximumBytes: 20,
      );
      final failuresBefore = tinyCache.trimFailures;
      await tinyCache.write(
        _request(path: '/library/pinned-a.jpg'),
        List<int>.filled(16, 1),
      );
      await tinyCache.write(
        _request(path: '/library/pinned-b.jpg'),
        List<int>.filled(16, 2),
      );
      expect(await tinyCache.sizeInBytes(), greaterThan(20));

      // Make every entry undeletable: eviction must record the failure (in
      // the diagnostic counter) rather than pretend the quota was enforced.
      final storage = Directory(
        p.join(temporaryDirectory.path, 'thumbnails', 'v1'),
      );
      await Process.run('chmod', <String>['-R', 'a-w', storage.path]);
      try {
        await tinyCache.trim();
      } finally {
        await Process.run('chmod', <String>['-R', 'u+w', storage.path]);
      }

      expect(tinyCache.trimFailures, greaterThan(failuresBefore));
      expect(await tinyCache.sizeInBytes(), greaterThan(20));

      // Once deletion works again the quota is actually enforced.
      await tinyCache.trim();
      expect(await tinyCache.sizeInBytes(), lessThanOrEqualTo(20));
    },
  );

  test('trim evicts oldest entries across stat chunks', () async {
    // More than one _sizeStatConcurrency chunk of distinct entries, with
    // the quota set so eviction must span chunks.
    final tinyCache = ThumbnailDiskCache(
      directoryResolver: () async => temporaryDirectory,
      maximumBytes: 600,
    );
    const count = 40;
    const bytesEach = 16;
    final base = DateTime.utc(2025);
    for (var i = 0; i < count; i++) {
      final file = await tinyCache.write(
        _request(path: '/library/chunk-$i.jpg'),
        List<int>.filled(bytesEach, i % 256),
      );
      await file.setLastModified(base.add(Duration(seconds: i)));
    }
    expect(await tinyCache.sizeInBytes(), count * bytesEach);

    await tinyCache.trim();

    // 90% target of 600 = 540: 640 - 7*16 = 528, so the 7 oldest go.
    final target = (600 * 0.9).floor();
    expect(await tinyCache.sizeInBytes(), lessThanOrEqualTo(target));
    expect(
      await tinyCache.read(_request(path: '/library/chunk-0.jpg')),
      isNull,
    );
    expect(
      await tinyCache.read(_request(path: '/library/chunk-6.jpg')),
      isNull,
    );
    expect(
      await tinyCache.read(_request(path: '/library/chunk-7.jpg')),
      isNotNull,
    );
    expect(
      await tinyCache.read(_request(path: '/library/chunk-39.jpg')),
      isNotNull,
    );
  });

  test(
    'concurrent writes survive concurrent trims without losing data',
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
    },
  );

  test('sizeInBytes sums many entries across stat chunks', () async {
    final roomyCache = ThumbnailDiskCache(
      directoryResolver: () async => temporaryDirectory,
      maximumBytes: 1024 * 1024,
    );
    // More than one _sizeStatConcurrency chunk of distinct entries.
    const count = 70;
    const bytesEach = 64;
    for (var i = 0; i < count; i++) {
      await roomyCache.write(
        _request(path: '/library/sized-$i.jpg'),
        List<int>.filled(bytesEach, i % 256),
      );
    }
    // Abandoned staging files never count toward the size.
    final storage = Directory(
      p.join(temporaryDirectory.path, 'thumbnails', 'v1'),
    );
    var sawSubdirectory = false;
    await for (final entity in storage.list()) {
      if (entity is Directory) {
        sawSubdirectory = true;
        await File(
          p.join(entity.path, 'orphan.jpg.tmp'),
        ).writeAsBytes(List<int>.filled(1000, 7));
      }
    }
    expect(sawSubdirectory, isTrue);

    expect(await roomyCache.sizeInBytes(), count * bytesEach);
  });
}
