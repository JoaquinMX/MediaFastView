import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/thumbnails/data/native_thumbnail_generator.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_coordinator.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_disk_cache.dart';
import 'package:media_fast_view/features/thumbnails/data/thumbnail_progress.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_request.dart';
import 'package:media_fast_view/features/thumbnails/domain/thumbnail_result.dart';

class _PendingGeneration {
  _PendingGeneration(this.requestId, this.request);

  final String requestId;
  final ThumbnailRequest request;
  final Completer<NativeThumbnail> completer = Completer<NativeThumbnail>();
}

class _ControlledGenerator implements ThumbnailGenerator {
  final List<_PendingGeneration> generations = <_PendingGeneration>[];
  final List<String> cancelledRequestIds = <String>[];
  int activeCount = 0;
  int maximumActiveCount = 0;
  bool completeOnCancel = true;

  @override
  Future<NativeThumbnail> generate(
    ThumbnailRequest request, {
    required String requestId,
  }) {
    final pending = _PendingGeneration(requestId, request);
    generations.add(pending);
    activeCount += 1;
    maximumActiveCount = activeCount > maximumActiveCount
        ? activeCount
        : maximumActiveCount;
    return pending.completer.future.whenComplete(() => activeCount -= 1);
  }

  @override
  Future<void> cancel(String requestId) async {
    cancelledRequestIds.add(requestId);
    final pending = generations
        .where((item) => item.requestId == requestId)
        .first;
    if (completeOnCancel && !pending.completer.isCompleted) {
      pending.completer.completeError(const ThumbnailCancelledException());
    }
  }

  void complete(int index) {
    generations[index].completer.complete(
      NativeThumbnail(
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
        fileExtension: 'jpg',
      ),
    );
  }
}

class _ProgressGenerator extends _ControlledGenerator
    implements ThumbnailGeneratorPreparationProgressSource {
  ThumbnailPreparationProgressCallback? progressCallback;
  String? progressRequestId;

  @override
  Future<NativeThumbnail> generateWithProgress(
    ThumbnailRequest request, {
    required String requestId,
    required ThumbnailPreparationProgressCallback onProgress,
  }) {
    progressCallback = onProgress;
    progressRequestId = requestId;
    onProgress(
      ThumbnailPreparationProgress(
        requestId: requestId,
        stage: ThumbnailPreparationStage.opening,
      ),
    );
    return generate(request, requestId: requestId);
  }

  void emit(ThumbnailPreparationStage stage) {
    final callback = progressCallback;
    final requestId = progressRequestId;
    if (callback == null || requestId == null) {
      return;
    }
    callback(ThumbnailPreparationProgress(requestId: requestId, stage: stage));
  }
}

class _GatedReadCache extends ThumbnailDiskCache {
  _GatedReadCache({required super.directoryResolver, this.gateFirstRead = false});

  final bool gateFirstRead;
  final Completer<File?> gate = Completer<File?>();
  int reads = 0;

  @override
  Future<File?> readForKey(String key) {
    reads += 1;
    if (gateFirstRead && reads == 1) {
      return gate.future;
    }
    return super.readForKey(key);
  }
}

class _CountingCache extends ThumbnailDiskCache {
  _CountingCache({required super.directoryResolver});

  int reads = 0;

  @override
  Future<File?> readForKey(String key) {
    reads += 1;
    return super.readForKey(key);
  }
}

class _KeyCountingCache extends ThumbnailDiskCache {
  _KeyCountingCache({required super.directoryResolver});

  int keyCalls = 0;

  @override
  String keyFor(ThumbnailRequest request) {
    keyCalls += 1;
    return super.keyFor(request);
  }
}

class _NeverReadCache extends ThumbnailDiskCache {
  _NeverReadCache({required super.directoryResolver});

  int reads = 0;

  @override
  Future<File?> readForKey(String key) {
    reads += 1;
    return Completer<File?>().future;
  }
}

ThumbnailRequest _diskRequest(String path) {
  return ThumbnailRequest(
    path: path,
    mediaType: MediaType.image,
    sourceSize: 10,
    sourceLastModified: DateTime.utc(2025),
    thumbnailSize: ThumbnailSize.medium,
    diskCacheEnabled: true,
  );
}

ThumbnailRequest _request(String path) {
  return ThumbnailRequest(
    path: path,
    mediaType: MediaType.image,
    sourceSize: 10,
    sourceLastModified: DateTime.utc(2025),
    thumbnailSize: ThumbnailSize.medium,
    diskCacheEnabled: false,
  );
}

void main() {
  late Directory temporaryDirectory;
  late _ControlledGenerator generator;
  late ThumbnailCoordinator coordinator;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'media-fast-view-thumbnail-coordinator-',
    );
    generator = _ControlledGenerator();
    coordinator = ThumbnailCoordinator(
      generator: generator,
      cache: ThumbnailDiskCache(
        directoryResolver: () async => temporaryDirectory,
      ),
    );
  });

  tearDown(() async {
    await coordinator.dispose();
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('coalesces equivalent in-flight requests', () async {
    final request = _request('/library/a.jpg');
    final first = coordinator.load(request);
    final second = coordinator.load(request);
    await Future<void>.delayed(Duration.zero);

    expect(generator.generations, hasLength(1));
    generator.complete(0);

    expect((await first).isCacheHit, isFalse);
    expect((await second).isCacheHit, isFalse);
  });

  test('replays progress when a subscriber joins a running job', () async {
    final progressGenerator = _ProgressGenerator();
    final progressCoordinator = ThumbnailCoordinator(
      generator: progressGenerator,
      cache: ThumbnailDiskCache(
        directoryResolver: () async => temporaryDirectory,
      ),
    );
    addTearDown(progressCoordinator.dispose);

    final request = _request('/library/in-flight.jpg');
    final first = progressCoordinator.load(request);
    await Future<void>.delayed(Duration.zero);
    expect(progressGenerator.generations, hasLength(1));

    final stages = <ThumbnailPreparationStage>[];
    final second = progressCoordinator.loadWithProgress(
      request,
      onProgress: (progress) => stages.add(progress.stage),
    );
    // The first opening event happened before the second subscriber joined.
    expect(stages, <ThumbnailPreparationStage>[
      ThumbnailPreparationStage.opening,
    ]);

    progressGenerator.emit(ThumbnailPreparationStage.decoding);
    progressGenerator.complete(0);
    await first;
    await second;
    expect(stages, <ThumbnailPreparationStage>[
      ThumbnailPreparationStage.opening,
      ThumbnailPreparationStage.decoding,
    ]);
  });

  test('reserves capacity for visible work while a batch is running', () async {
    final firstBackground = coordinator.load(
      _request('/library/background-1.jpg'),
      priority: ThumbnailPriority.background,
    );
    final secondBackground = coordinator.load(
      _request('/library/background-2.jpg'),
      priority: ThumbnailPriority.background,
    );
    final visible = coordinator.load(_request('/library/visible.jpg'));
    await Future<void>.delayed(Duration.zero);

    expect(generator.generations.map((item) => item.request.path), <String>[
      '/library/background-1.jpg',
      '/library/visible.jpg',
    ]);
    expect(generator.maximumActiveCount, 2);

    generator.complete(1);
    await visible;
    expect(generator.generations, hasLength(2));

    generator.complete(0);
    await firstBackground;
    await Future<void>.delayed(Duration.zero);
    expect(generator.generations[2].request.path, '/library/background-2.jpg');
    generator.complete(2);
    await secondBackground;
  });

  test('cancels native work when its final subscriber leaves', () async {
    final cancellationToken = ThumbnailCancellationToken();
    final future = coordinator.load(
      _request('/library/cancel.jpg'),
      cancellationToken: cancellationToken,
    );
    final expectation = expectLater(
      future,
      throwsA(isA<ThumbnailCancelledException>()),
    );
    await Future<void>.delayed(Duration.zero);

    cancellationToken.cancel();

    await expectation;
    expect(generator.cancelledRequestIds, <String>[
      generator.generations.single.requestId,
    ]);
  });

  test(
    'does not attach new work to a native request being cancelled',
    () async {
      generator.completeOnCancel = false;
      final request = _request('/library/fast-scroll.jpg');
      final cancellationToken = ThumbnailCancellationToken();
      final first = coordinator.load(
        request,
        cancellationToken: cancellationToken,
      );
      final firstExpectation = expectLater(
        first,
        throwsA(isA<ThumbnailCancelledException>()),
      );
      await Future<void>.delayed(Duration.zero);

      cancellationToken.cancel();
      await firstExpectation;
      final second = coordinator.load(request);
      await Future<void>.delayed(Duration.zero);

      expect(generator.generations, hasLength(2));
      expect(
        generator.generations[1].requestId,
        isNot(generator.generations[0].requestId),
      );

      generator.complete(1);
      await second;
      generator.generations[0].completer.completeError(
        const ThumbnailCancelledException(),
      );
      await Future<void>.delayed(Duration.zero);
    },
  );

  test(
    'coalesces concurrent disk lookups into one read and one generation',
    () async {
      final countingCache = _CountingCache(
        directoryResolver: () async => temporaryDirectory,
      );
      final diskCoordinator = ThumbnailCoordinator(
        generator: generator,
        cache: countingCache,
      );
      addTearDown(diskCoordinator.dispose);

      final request = _diskRequest('/library/shared-miss.jpg');
      final futures = <Future<ThumbnailResult>>[
        for (var i = 0; i < 5; i++) diskCoordinator.load(request),
      ];
      // Real disk I/O backs the shared lookup; wait until it resolves and
      // the single generation starts instead of assuming one event-loop
      // turn is enough.
      for (
        var i = 0;
        i < 100 && generator.generations.isEmpty;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      expect(countingCache.reads, 1);
      expect(generator.generations, hasLength(1));
      generator.complete(0);

      final results = await Future.wait(futures);
      expect(results, hasLength(5));
      for (final result in results) {
        expect(result.isCacheHit, isFalse);
        expect(result.payload, isA<FileThumbnailPayload>());
      }
    },
  );

  test(
    'serves concurrent cache hits from one lookup without native work',
    () async {
      final countingCache = _CountingCache(
        directoryResolver: () async => temporaryDirectory,
      );
      final diskCoordinator = ThumbnailCoordinator(
        generator: generator,
        cache: countingCache,
      );
      addTearDown(diskCoordinator.dispose);

      final request = _diskRequest('/library/shared-hit.jpg');
      final written = await countingCache.write(
        request,
        List<int>.filled(16, 7),
      );
      countingCache.reads = 0;

      final futures = <Future<ThumbnailResult>>[
        for (var i = 0; i < 5; i++) diskCoordinator.load(request),
      ];
      final results = await Future.wait(futures);

      expect(countingCache.reads, 1);
      expect(generator.generations, isEmpty);
      for (final result in results) {
        expect(result.isCacheHit, isTrue);
        final payload = result.payload;
        expect(payload, isA<FileThumbnailPayload>());
        expect(
          (payload as FileThumbnailPayload).path,
          written.path,
        );
        expect(await File(payload.path).exists(), isTrue);
      }
    },
  );

  test(
    'cancelling one disk-lookup subscriber leaves the other unaffected',
    () async {
      final countingCache = _CountingCache(
        directoryResolver: () async => temporaryDirectory,
      );
      final diskCoordinator = ThumbnailCoordinator(
        generator: generator,
        cache: countingCache,
      );
      addTearDown(diskCoordinator.dispose);

      final request = _diskRequest('/library/shared-cancel.jpg');
      await countingCache.write(request, List<int>.filled(16, 7));

      final cancellationToken = ThumbnailCancellationToken();
      final first = diskCoordinator.load(
        request,
        cancellationToken: cancellationToken,
      );
      final second = diskCoordinator.load(request);
      cancellationToken.cancel();

      await expectLater(
        first,
        throwsA(isA<ThumbnailCancelledException>()),
      );
      final result = await second;
      expect(result.isCacheHit, isTrue);
      expect(generator.generations, isEmpty);
    },
  );

  test(
    'cancelling one generation subscriber leaves the other unaffected',
    () async {
      final cancellationToken = ThumbnailCancellationToken();
      final request = _request('/library/shared-generation.jpg');
      final first = coordinator.load(
        request,
        cancellationToken: cancellationToken,
      );
      final second = coordinator.load(request);
      await Future<void>.delayed(Duration.zero);
      expect(generator.generations, hasLength(1));

      cancellationToken.cancel();
      await expectLater(
        first,
        throwsA(isA<ThumbnailCancelledException>()),
      );
      expect(generator.cancelledRequestIds, isEmpty);

      generator.complete(0);
      final result = await second;
      expect(result.isCacheHit, isFalse);
    },
  );

  test(
    'a timed-out disk lookup releases its key so later loads retry',
    () async {
      const lookupTimeout = Duration(milliseconds: 50);
      final gatedCache = _GatedReadCache(
        directoryResolver: () async => temporaryDirectory,
        gateFirstRead: true,
      );
      final retryCoordinator = ThumbnailCoordinator(
        generator: generator,
        cache: gatedCache,
        diskLookupTimeout: lookupTimeout,
      );
      addTearDown(retryCoordinator.dispose);

      final request = _diskRequest('/library/wedged-lookup.jpg');
      final stopwatch = Stopwatch()..start();
      final wedged = retryCoordinator.load(request);
      await expectLater(wedged, throwsA(isA<TimeoutException>()));
      // The lookup was bounded instead of hanging forever.
      expect(stopwatch.elapsed, greaterThanOrEqualTo(lookupTimeout));
      expect(gatedCache.reads, 1);

      // The key was dropped on timeout: unblock the cache and retry. The
      // second load re-resolves (instead of reusing the wedged future) and
      // proceeds to generation.
      gatedCache.gate.complete(null);
      final retried = retryCoordinator.load(request);
      for (
        var i = 0;
        i < 100 && generator.generations.isEmpty;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(gatedCache.reads, 2);
      expect(generator.generations, hasLength(1));
      generator.complete(0);

      final result = await retried;
      expect(result.isCacheHit, isFalse);
      expect(result.payload, isA<FileThumbnailPayload>());
    },
  );

  test('disk lookups arm no zone timer unless a timeout is supplied', () async {
    final neverCache = _NeverReadCache(
      directoryResolver: () async => temporaryDirectory,
    );
    final defaultCoordinator = ThumbnailCoordinator(
      generator: generator,
      cache: neverCache,
    );
    addTearDown(defaultCoordinator.dispose);
    // Opt-in contract: the default is null (pre-R1 behavior).
    expect(defaultCoordinator.diskLookupTimeout, isNull);

    ZoneSpecification countingSpec(void Function() onTimer) {
      return ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          onTimer();
          return parent.createTimer(zone, duration, callback);
        },
        createPeriodicTimer: (self, parent, zone, period, callback) {
          onTimer();
          return parent.createPeriodicTimer(zone, period, callback);
        },
      );
    }

    final request = _diskRequest('/library/default-no-timer.jpg');
    var defaultTimerCount = 0;
    late final Future<ThumbnailResult> defaultPending;
    runZoned(() {
      defaultPending = defaultCoordinator.load(request);
    }, zoneSpecification: countingSpec(() => defaultTimerCount += 1));

    // Real prod path exercised: the shared read started...
    expect(neverCache.reads, 1);
    // ...without arming any zone timer.
    expect(defaultTimerCount, 0);
    unawaited(defaultPending.then((_) {}, onError: (_) {}));

    // Positive control: an explicit timeout arms exactly one zone timer and
    // bounds the wedged lookup, proving this test observes timer creation
    // instead of passing vacuously.
    final timedCoordinator = ThumbnailCoordinator(
      generator: generator,
      cache: neverCache,
      diskLookupTimeout: const Duration(milliseconds: 50),
    );
    addTearDown(timedCoordinator.dispose);
    expect(
      timedCoordinator.diskLookupTimeout,
      const Duration(milliseconds: 50),
    );
    var timedTimerCount = 0;
    late final Future<ThumbnailResult> timedPending;
    runZoned(() {
      timedPending = timedCoordinator.load(request);
    }, zoneSpecification: countingSpec(() => timedTimerCount += 1));
    expect(neverCache.reads, 2);
    expect(timedTimerCount, 1);
    await expectLater(timedPending, throwsA(isA<TimeoutException>()));
  });

  test('computes the cache key once per load', () async {
    final countingCache = _KeyCountingCache(
      directoryResolver: () async => temporaryDirectory,
    );
    final countingCoordinator = ThumbnailCoordinator(
      generator: generator,
      cache: countingCache,
    );
    addTearDown(countingCoordinator.dispose);

    // Disk-enabled load: one hash feeds the shared-lookup key, the disk
    // read itself, and the job-dedup key (previously three hashes).
    final diskFuture = countingCoordinator.load(
      _diskRequest('/library/key-once.jpg'),
    );
    // Absorb unhandled errors if an intermediate expect fails below:
    // the pending load still settles, but must not fault the next test.
    unawaited(diskFuture.then((_) {}, onError: (_) {}));
    for (
      var i = 0;
      i < 100 && generator.generations.isEmpty;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(countingCache.keyCalls, 1);
    expect(generator.generations, hasLength(1));
    generator.complete(0);
    await diskFuture;
    expect(countingCache.keyCalls, 1);

    // Memory-only load: still a single hash for the job-dedup key.
    final memoryFuture = countingCoordinator.load(
      _request('/library/key-once-memory.jpg'),
    );
    unawaited(memoryFuture.then((_) {}, onError: (_) {}));
    for (
      var i = 0;
      i < 100 && generator.generations.length < 2;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(countingCache.keyCalls, 2);
    generator.complete(1);
    await memoryFuture;
    expect(countingCache.keyCalls, 2);

    // Disk-hit path: reloading the same disk-enabled request re-hashes
    // exactly once and resolves from the cache with no new generation.
    final hitFuture = countingCoordinator.load(
      _diskRequest('/library/key-once.jpg'),
    );
    unawaited(hitFuture.then((_) {}, onError: (_) {}));
    final hit = await hitFuture;
    expect(hit.isCacheHit, isTrue);
    expect(countingCache.keyCalls, 3);
    expect(generator.generations, hasLength(2));
  });

  test('dispatches queued visible jobs in FIFO order', () async {
    const count = 20;
    final futures = <Future<ThumbnailResult>>[
      for (var i = 0; i < count; i++)
        coordinator.load(_request('/library/fifo-$i.jpg')),
    ];
    await Future<void>.delayed(Duration.zero);

    // Only the concurrency budget starts; the rest wait in queue order.
    expect(generator.generations, hasLength(2));
    for (var i = 0; i < count; i++) {
      expect(
        generator.generations[i].request.path,
        '/library/fifo-$i.jpg',
      );
      generator.complete(i);
      await Future<void>.delayed(Duration.zero);
    }
    for (final future in futures) {
      expect((await future).isCacheHit, isFalse);
    }
  });

  test('bookmark swap on a queued job stays under one cache key', () async {
    ThumbnailRequest diskRequest(String path, String? bookmark) {
      return ThumbnailRequest(
        path: path,
        mediaType: MediaType.image,
        sourceSize: 10,
        sourceLastModified: DateTime.utc(2025),
        thumbnailSize: ThumbnailSize.medium,
        diskCacheEnabled: true,
        bookmarkData: bookmark,
      );
    }

    // Occupy both decoder slots so the disk loads below stay queued and
    // the second one joins (and swaps) the first's job pre-start.
    final blocker1 = coordinator.load(_request('/library/block-1.jpg'));
    final blocker2 = coordinator.load(_request('/library/block-2.jpg'));
    for (
      var i = 0;
      i < 100 && generator.generations.length < 2;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(generator.generations, hasLength(2));

    final first = coordinator.load(diskRequest('/library/swap.jpg', null));
    unawaited(first.then((_) {}, onError: (_) {}));
    final second = coordinator.load(diskRequest('/library/swap.jpg', 'x'));
    unawaited(second.then((_) {}, onError: (_) {}));
    await Future<void>.delayed(Duration.zero);
    // One job for both subscribers: no native work started while blocked.
    expect(generator.generations, hasLength(2));

    generator.complete(0);
    await blocker1;
    generator.complete(1);
    await blocker2;
    for (
      var i = 0;
      i < 100 && generator.generations.length < 3;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(generator.generations, hasLength(3));
    generator.complete(2);
    expect((await first).isCacheHit, isFalse);
    expect((await second).isCacheHit, isFalse);

    // The write landed under the shared key: reloading with the bookmark
    // resolves from the cache even though the job was created bookmarkless.
    final hit = await coordinator.load(
      diskRequest('/library/swap.jpg', 'x'),
    );
    expect(hit.isCacheHit, isTrue);
    expect(generator.generations, hasLength(3));
  });

  test('dispose drops in-flight disk lookups', () async {
    final gatedCache = _GatedReadCache(
      directoryResolver: () async => temporaryDirectory,
      gateFirstRead: true,
    );
    final disposingCoordinator = ThumbnailCoordinator(
      generator: generator,
      cache: gatedCache,
      diskLookupTimeout: const Duration(milliseconds: 50),
    );

    final request = _diskRequest('/library/dispose-during-lookup.jpg');
    final pending = disposingCoordinator.load(request);
    final pendingExpectation = expectLater(
      pending,
      throwsA(isA<TimeoutException>()),
    );

    // Dispose must return promptly even with a lookup in flight, and must
    // not leave the key wedged behind.
    await disposingCoordinator.dispose().timeout(
      const Duration(seconds: 5),
    );
    await pendingExpectation;
    expect(gatedCache.reads, 1);

    // The coordinator is shut down: new loads are rejected immediately.
    await expectLater(
      disposingCoordinator.load(request),
      throwsA(isA<ThumbnailCancelledException>()),
    );
  });
}
