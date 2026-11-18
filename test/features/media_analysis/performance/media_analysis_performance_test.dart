// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/media_analysis/data/repositories/media_analysis_repository_impl.dart';
import 'package:media_fast_view/features/media_analysis/data/services/media_analysis_inference_scheduler.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_cache_entry.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_description.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_preparation.dart';
import 'package:media_fast_view/features/media_analysis/domain/entities/media_analysis_request.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_cache.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_file_metadata_reader.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_native_bridge.dart';
import 'package:media_fast_view/features/media_analysis/domain/repositories/media_analysis_repository.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_cache_store.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_file_metadata_reader.dart';

// Comparative benchmarks for the P01-P03 optimization track (P04).
//
// Pre-change anchors measured 2026-11-18 on this machine:
//   reconcilePage 256 cached x5: min=57 med=59 max=61 ms
//   scheduler 16 tasks x5 ms:  0/0/0, evals=136 per run (excl. gate)
//   scheduler 64 tasks x5 ms:  2/2/3, evals=2080 per run (excl. gate)
//   scheduler 256 tasks x5 ms: 9/10/11, evals=32896 per run (excl. gate)
// Post-change expectations with P01-P03 applied (report honestly):
//   scheduler evals reduced ~47-50% to 72/1056/16512 (asserted exactly)
//   description construction -14..-61% ns/op depending on config (printed)
//   page timing noise-dominated: real filesystem/disk-cache costs (printed)
// Wall-clock timings are print-only. Gates assert counts, identity reuse,
// and outcomes — never timing thresholds.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cold then warm preparation metadata counts with sink', () async {
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-perf-cold-sink-',
    );
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/image.jpg');
    await file.writeAsBytes(<int>[1, 2, 3]);
    final native = _FakeNativeBridge();
    final counting = _CountingMetadataReader(
      const LocalSimilarMediaFileMetadataReader(),
    );
    final sink = _FakeProjectionSink();
    final repository = _repository(
      root,
      native,
      metadataReader: counting,
      projectionSink: sink,
      maximumEntries: 64,
    );
    final request = _request(file.path);

    final fresh = await repository.prepare(request);
    expect(fresh.wasCached, isFalse);
    expect(counting.reads, 3);
    expect(native.describeCount, 1);
    expect(fresh.description.subjects['cat'], .9);
    expect(fresh.description.visualDescriptors, hasLength(1));
    expect(fresh.description.frameTimestampsMs, <int?>[1200]);
    expect(sink.projections, hasLength(1));
    expect(sink.projections.single.description.subjects['cat'], .9);
    expect(sink.projections.single.fingerprint, fresh.fingerprint);
    expect(sink.projections.single.recipe, 'recipe-1');

    final stat = await file.stat();
    final expectedFingerprint = mediaAnalysisFingerprint(
      size: stat.size,
      lastModified: stat.modified,
      timestampMs: null,
    );
    expect(fresh.fingerprint, expectedFingerprint);

    counting.reads = 0;
    final warm = await repository.prepare(request);
    expect(warm.wasCached, isTrue);
    expect(counting.reads, 2);
    expect(native.describeCount, 1);
    expect(warm.fingerprint, fresh.fingerprint);
    expect(warm.description.subjects, fresh.description.subjects);
    expect(sink.projections, hasLength(2));
    expect(sink.projections.last.fingerprint, fresh.fingerprint);

    // Repository restart reuses the disk cache without new Vision work.
    final restarted = _repository(
      root,
      native,
      metadataReader: counting,
      projectionSink: sink,
      maximumEntries: 64,
    );
    counting.reads = 0;
    final afterRestart = await restarted.prepare(request);
    expect(afterRestart.wasCached, isTrue);
    expect(native.describeCount, 1);
    expect(afterRestart.fingerprint, fresh.fingerprint);
    expect(
      afterRestart.description.visualDescriptors.single,
      fresh.description.visualDescriptors.single,
    );
  });

  test('cold then warm preparation metadata counts without sink', () async {
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-perf-cold-bare-',
    );
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/image.jpg');
    await file.writeAsBytes(<int>[1, 2, 3]);
    final native = _FakeNativeBridge();
    final counting = _CountingMetadataReader(
      const LocalSimilarMediaFileMetadataReader(),
    );
    final repository = _repository(
      root,
      native,
      metadataReader: counting,
      maximumEntries: 64,
    );
    final request = _request(file.path);

    final fresh = await repository.prepare(request);
    expect(fresh.wasCached, isFalse);
    expect(counting.reads, 2);
    expect(native.describeCount, 1);
    expect(fresh.description.subjects['cat'], .9);

    counting.reads = 0;
    final warm = await repository.prepare(request);
    expect(warm.wasCached, isTrue);
    expect(counting.reads, 1);
    expect(native.describeCount, 1);
    expect(warm.fingerprint, fresh.fingerprint);
  });

  test('failure cache reads: ordinary miss, retry, and hit', () async {
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-perf-failure-reads-',
    );
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/image.jpg');
    await file.writeAsBytes(<int>[1, 2, 3]);
    final native = _FakeNativeBridge()..fail = true;
    final cache = _CountingCache(
      SimilarMediaCacheStore(rootDirectory: root, maximumEntries: 64),
    );
    final repository = _repository(root, native, cache: cache);
    final request = _request(file.path);

    await expectLater(repository.prepare(request), throwsA(isA<StateError>()));
    expect(cache.descriptionReads, 1);
    expect(cache.failureReads, 1);

    cache.descriptionReads = 0;
    cache.failureReads = 0;
    await expectLater(
      repository.prepare(request),
      throwsA(isA<MediaAnalysisSuppressedFailureException>()),
    );
    expect(cache.descriptionReads, 1);
    expect(cache.failureReads, 1);
    expect(native.describeCount, 1);

    native.fail = false;
    cache.descriptionReads = 0;
    cache.failureReads = 0;
    final retry = await repository.prepare(request.copyWith(retryFailed: true));
    expect(retry.wasCached, isFalse);
    expect(cache.descriptionReads, 1);
    expect(cache.failureReads, 0);
    expect(native.describeCount, 2);
    expect(retry.description.subjects['cat'], .9);

    cache.descriptionReads = 0;
    cache.failureReads = 0;
    final hit = await repository.prepare(request);
    expect(hit.wasCached, isTrue);
    expect(cache.descriptionReads, 1);
    expect(cache.failureReads, 0);
    expect(native.describeCount, 2);
    expect(hit.fingerprint, retry.fingerprint);
  });

  test('compatible in-flight burst issues one native describe', () async {
    const burst = 16;
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-perf-burst-',
    );
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/image.jpg');
    await file.writeAsBytes(<int>[1, 2, 3]);
    final native = _FakeNativeBridge()
      ..holdDescription = true
      ..latency = Duration.zero;
    final sink = _FakeProjectionSink();
    final repository = _repository(
      root,
      native,
      projectionSink: sink,
      maximumEntries: 64,
    );
    final request = _request(file.path);

    final futures = <Future<MediaAnalysisPreparation>>[
      repository.prepare(request),
    ];
    await native.started.future.timeout(const Duration(seconds: 15));
    for (var i = 1; i < burst; i++) {
      futures.add(repository.prepare(request));
    }
    native.completeDescription();
    final results = await Future.wait(futures);

    expect(native.describeCount, 1);
    expect(results, hasLength(burst));
    // P02: identical request instances sharing one in-flight task reuse the
    // shared preparation instead of building re-keyed copies per subscriber.
    for (final result in results.skip(1)) {
      expect(identical(result, results.first), isTrue);
    }
    for (final result in results) {
      expect(result.wasCached, isFalse);
      expect(result.fingerprint, results.first.fingerprint);
      expect(result.description.subjects['cat'], .9);
      expect(result.description.visualDescriptors.single, <int>[1, 2, 3]);
    }
    expect(sink.projections, hasLength(burst));
    for (final projection in sink.projections) {
      expect(projection.fingerprint, results.first.fingerprint);
      expect(projection.description.subjects['cat'], .9);
    }
  });

  test('256-asset cached reconciliation page is ordered and cheap', () async {
    const assetCount = 256;
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-perf-page-',
    );
    addTearDown(() => root.delete(recursive: true));
    final native = _FakeNativeBridge();
    final counting = _CountingMetadataReader(
      const LocalSimilarMediaFileMetadataReader(),
    );
    final sink = _FakeProjectionSink();
    final repository = _repository(
      root,
      native,
      metadataReader: counting,
      projectionSink: sink,
      maximumEntries: 1024,
    );
    final paths = <String>[];
    for (var i = 0; i < assetCount; i++) {
      final file = File('${root.path}/asset-$i.jpg');
      await file.writeAsBytes(<int>[i % 251, (i + 1) % 251, (i + 2) % 251]);
      paths.add(file.path);
    }
    List<MediaAnalysisRequest> fixtures() => <MediaAnalysisRequest>[
      for (var i = 0; i < assetCount; i++)
        _requestFull(
          paths[i],
          assetId: 'asset-$i',
          mediaId: 'media-$i',
          revision: 'revision-1',
        ),
    ];

    // Warm the disk cache once (miss -> native -> write per asset).
    final warmRequests = fixtures();
    for (final request in warmRequests) {
      final preparation = await repository.prepare(request);
      expect(preparation.wasCached, isFalse);
    }
    final warmDescribes = native.describeCount;
    expect(warmDescribes, assetCount);

    // Warmup iterations before measurement (identical fixtures).
    for (var i = 0; i < 2; i++) {
      final warmup = await repository.reconcilePage(fixtures());
      expect(warmup.processed, assetCount);
      expect(warmup.failures, isEmpty);
    }

    // Repeated timed runs: assert only counts and correctness.
    final elapsedMs = <int>[];
    for (var run = 0; run < 5; run++) {
      counting.reads = 0;
      final beforeSink = sink.projections.length;
      final beforeNative = native.describeCount;
      final stopwatch = Stopwatch()..start();
      final result = await repository.reconcilePage(fixtures());
      stopwatch.stop();
      elapsedMs.add(stopwatch.elapsedMilliseconds);
      expect(result.processed, assetCount);
      expect(result.failures, isEmpty);
      expect(result.isCancelled, isFalse);
      // Cached hit with a sink: initial metadata read + projection
      // source revalidation per asset.
      expect(counting.reads, assetCount * 2);
      expect(native.describeCount, beforeNative);
      expect(sink.projections.length, beforeSink + assetCount);
      final page = sink.projections.sublist(beforeSink);
      for (var i = 0; i < assetCount; i++) {
        expect(page[i].assetId, 'asset-$i');
        expect(page[i].mediaId, 'media-$i');
        expect(page[i].description.subjects['cat'], .9);
        expect(page[i].recipe, 'recipe-1');
      }
    }
    elapsedMs.sort();
    final median = elapsedMs[elapsedMs.length ~/ 2];
    print(
      'reconcilePage 256 cached x5 elapsedMs min=${elapsedMs.first} '
      'med=$median max=${elapsedMs.last} runs=$elapsedMs',
    );
  });

  test('reconciliation preserves failure ordering', () async {
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-perf-failure-order-',
    );
    addTearDown(() => root.delete(recursive: true));
    final native = _FakeNativeBridge();
    final sink = _FakeProjectionSink();
    final repository = _repository(
      root,
      native,
      projectionSink: sink,
      maximumEntries: 64,
    );
    final paths = <String>[];
    for (var i = 0; i < 6; i++) {
      final file = File('${root.path}/item-$i.jpg');
      await file.writeAsBytes(<int>[i, i + 1, i + 2]);
      paths.add(file.path);
    }
    // Remove two files so their prepares fail deterministically.
    await File(paths[1]).delete();
    await File(paths[4]).delete();
    final requests = <MediaAnalysisRequest>[
      for (var i = 0; i < 6; i++)
        _requestFull(
          paths[i],
          assetId: 'asset-$i',
          mediaId: 'media-$i',
          revision: 'revision-1',
        ),
    ];

    final result = await repository.reconcilePage(requests);

    expect(result.processed, 6);
    expect(result.isCancelled, isFalse);
    expect(result.failures, hasLength(2));
    expect(
      result.failures[0].toString(),
      contains('item-1.jpg'),
      reason: 'failures must follow request order',
    );
    expect(result.failures[1].toString(), contains('item-4.jpg'));
    expect(sink.projections.map((p) => p.assetId).toList(), <String>[
      'asset-0',
      'asset-2',
      'asset-3',
      'asset-5',
    ]);
  });

  test('reconciliation cancellation stops before the next request', () async {
    const assetCount = 256;
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-perf-cancel-',
    );
    addTearDown(() => root.delete(recursive: true));
    final native = _FakeNativeBridge();
    final counting = _CountingMetadataReader(
      const LocalSimilarMediaFileMetadataReader(),
    );
    // Pre-warm without cancellation.
    final seeder = _repository(
      root,
      native,
      metadataReader: const LocalSimilarMediaFileMetadataReader(),
      maximumEntries: 1024,
    );
    final paths = <String>[];
    for (var i = 0; i < assetCount; i++) {
      final file = File('${root.path}/asset-$i.jpg');
      await file.writeAsBytes(<int>[i % 251, (i + 3) % 251, 7]);
      paths.add(file.path);
    }
    for (var i = 0; i < assetCount; i++) {
      await seeder.prepare(
        _requestFull(
          paths[i],
          assetId: 'asset-$i',
          mediaId: 'media-$i',
          revision: 'revision-1',
        ),
      );
    }
    expect(native.describeCount, assetCount);

    final cancellation = _TestCancellation();
    final sink = _CancellingSink(cancellation, cancelAfter: 10);
    final repository = _repository(
      root,
      native,
      metadataReader: counting,
      projectionSink: sink,
      maximumEntries: 1024,
    );
    final requests = <MediaAnalysisRequest>[
      for (var i = 0; i < assetCount; i++)
        _requestFull(
          paths[i],
          assetId: 'asset-$i',
          mediaId: 'media-$i',
          revision: 'revision-1',
        ),
    ];
    counting.reads = 0;
    final result = await repository.reconcilePage(
      requests,
      cancellation: cancellation,
    );

    expect(cancellation.isCancelled, isTrue);
    expect(result.isCancelled, isTrue);
    expect(result.processed, lessThan(assetCount));
    expect(result.processed, greaterThanOrEqualTo(9));
    expect(counting.reads, lessThan(assetCount * 2));
    expect(native.describeCount, assetCount);
  });

  test('scheduler scales with linear per-dispatch evaluation', () async {
    // Bound documentation: the scheduler performs a single linear pass over
    // the queued tasks per dispatch (each queued task's priority callback is
    // evaluated at most once per dispatch). A bursty enqueue of N tasks
    // behind one running gate therefore costs at most N + (N-1) + ... + 1 =
    // N(N+1)/2 evaluations total, which is <= N * 150 for every N <= 256
    // exercised here. Idle (non-bursty) enqueue costs exactly N evaluations.
    // With the P01 early-stop scan, the alternating foreground/background
    // burst below dispatches foreground i=2m after m+1 evaluations and then
    // drains the N/2 backgrounds one per pass: (N/2)(N/2+1) total, i.e.
    // exactly 72/1056/16512 for N = 16/64/256 (excl. gate), vs 136/2080/32896
    // pre-change (~47-50% fewer evaluations). Asserted exactly: deterministic
    // serial dispatch, pure priority callbacks.
    const constantFactor = 150;
    const optimizedEvaluations = <int, int>{16: 72, 64: 1056, 256: 16512};
    for (final taskCount in <int>[16, 64, 256]) {
      // Warmup with identical shape before measurement.
      await _runSchedulerWorkload(taskCount, constantFactor, warmup: true);
      final elapsedMs = <int>[];
      final evaluationCounts = <int>[];
      for (var run = 0; run < 5; run++) {
        final outcome = await _runSchedulerWorkload(
          taskCount,
          constantFactor,
        );
        elapsedMs.add(outcome.elapsedMs);
        evaluationCounts.add(outcome.evaluations);
        expect(
          outcome.evaluations,
          optimizedEvaluations[taskCount],
          reason:
              'P01 early-stop must hold: $taskCount alternating tasks cost '
              '${optimizedEvaluations[taskCount]} evaluations, not '
              '${outcome.evaluations}',
        );
      }
      elapsedMs.sort();
      final median = elapsedMs[elapsedMs.length ~/ 2];
      print(
        'scheduler $taskCount tasks x5 elapsedMs min=${elapsedMs.first} '
        'med=$median max=${elapsedMs.last} runs=$elapsedMs '
        'evals=$evaluationCounts',
      );
    }
  });

  test('warm cached prepare batch is stable and cheap', () async {
    // Fixture: 1 asset (3-byte file), disk cache warm, projection sink
    // attached, maximumEntries 64. Batch: 100 warm prepare calls under one
    // high-resolution stopwatch after 5 identical warmup calls.
    const batch = 100;
    const warmups = 5;
    final root = await Directory.systemTemp.createTemp(
      'media-analysis-perf-warm-batch-',
    );
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/image.jpg');
    await file.writeAsBytes(<int>[1, 2, 3]);
    final native = _FakeNativeBridge();
    final counting = _CountingMetadataReader(
      const LocalSimilarMediaFileMetadataReader(),
    );
    final sink = _FakeProjectionSink();
    final repository = _repository(
      root,
      native,
      metadataReader: counting,
      projectionSink: sink,
      maximumEntries: 64,
    );
    final request = _request(file.path);

    final cold = await repository.prepare(request);
    expect(cold.wasCached, isFalse);
    expect(cold.description.subjects['cat'], .9);
    expect(native.describeCount, 1);

    for (var i = 0; i < warmups; i++) {
      final warmup = await repository.prepare(request);
      expect(warmup.wasCached, isTrue);
    }
    expect(native.describeCount, 1);

    counting.reads = 0;
    final beforeNative = native.describeCount;
    final beforeSink = sink.projections.length;
    final stopwatch = Stopwatch()..start();
    var last = cold;
    for (var i = 0; i < batch; i++) {
      last = await repository.prepare(request);
    }
    stopwatch.stop();

    // Cached hit with a sink: one metadata read plus one projection source
    // revalidation per prepare; no new Vision work; one projection each.
    expect(counting.reads, batch * 2);
    expect(native.describeCount, beforeNative);
    expect(sink.projections.length, beforeSink + batch);
    expect(last.wasCached, isTrue);
    expect(last.fingerprint, cold.fingerprint);
    expect(last.description.subjects, cold.description.subjects);
    expect(
      last.description.visualDescriptors.single,
      Uint8List.fromList(<int>[1, 2, 3]),
    );
    expect(last.description.frameTimestampsMs, <int?>[1200]);
    final usPerOp = stopwatch.elapsedMicroseconds / batch;
    print(
      'warm prepare cached x$batch totalUs=${stopwatch.elapsedMicroseconds} '
      'us/op=${usPerOp.toStringAsFixed(1)} reads=${counting.reads} '
      'describes=${native.describeCount - beforeNative}',
    );
  });

  test('description construction batches share defaults', () async {
    // Fixture sizes (documented): config A builds n=1 descriptor with
    // omitted frame metadata (default path), batch 20000; config B builds
    // n=12 descriptors with explicit frame metadata, batch 2000. JIT warmup
    // precedes each timed batch. Timing is print-only; gates assert checked
    // outputs plus P03 default-sharing identity (allocation improvement).
    const batchA = 20000;
    const batchB = 2000;
    final sourceDescriptor = Uint8List.fromList(<int>[1, 2, 3]);
    final descriptors12 = <Uint8List>[
      for (var i = 0; i < 12; i++) Uint8List.fromList(<int>[i, i + 1]),
    ];
    final frameTimestamps12 = <int?>[
      for (var i = 0; i < 12; i++) i * 100,
    ];
    final frameSubjects12 = <Map<String, double>>[
      for (var i = 0; i < 12; i++) i.isEven
          ? const <String, double>{}
          : <String, double>{'cat': 0.1 * i},
    ];

    MediaAnalysisDescription buildA() => MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: <Uint8List>[sourceDescriptor],
      subjects: const <String, double>{'cat': .9},
    );
    MediaAnalysisDescription buildB() => MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: descriptors12,
      subjects: const <String, double>{'cat': .9},
      frameTimestampsMs: frameTimestamps12,
      frameSubjects: frameSubjects12,
    );

    // Checked outputs for config A (default frame metadata).
    final sampleA = buildA();
    expect(sampleA.subjects['cat'], .9);
    expect(sampleA.visualDescriptors, hasLength(1));
    expect(sampleA.visualDescriptors.single, <int>[1, 2, 3]);
    expect(sampleA.frameTimestampsMs, <int?>[null]);
    expect(sampleA.frameSubjects, hasLength(1));
    expect(sampleA.frameSubjects.single, isEmpty);
    expect(sampleA.isComplete, isTrue);
    // Snapshot semantics preserved: later caller mutation is invisible, and
    // the descriptor bytes are copied, not aliased.
    sourceDescriptor[0] = 9;
    expect(sampleA.visualDescriptors.single, <int>[1, 2, 3]);
    expect(identical(sampleA.visualDescriptors.single, sourceDescriptor),
        isFalse);
    sourceDescriptor[0] = 1;

    // Checked outputs for config B (explicit frame metadata, n=12).
    final sampleB = buildB();
    expect(sampleB.visualDescriptors, hasLength(12));
    expect(sampleB.frameTimestampsMs, hasLength(12));
    expect(sampleB.frameTimestampsMs.first, 0);
    expect(sampleB.frameTimestampsMs.last, 1100);
    expect(sampleB.frameSubjects, hasLength(12));
    expect(sampleB.frameSubjects[1]['cat'], closeTo(.1, 1e-9));
    expect(
      () => sampleB.frameSubjects[1]['cat'] = .5,
      throwsUnsupportedError,
    );

    // P03 allocation gates: empty/default collections reuse shared consts.
    final emptyA = MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: const <Uint8List>[],
      subjects: const <String, double>{},
    );
    final emptyB = MediaAnalysisDescription(
      recipe: 'recipe-1',
      visualDescriptors: <Uint8List>[],
      subjects: <String, double>{},
    );
    expect(emptyA.isComplete, isFalse);
    expect(identical(emptyA.visualDescriptors, emptyB.visualDescriptors),
        isTrue);
    expect(identical(emptyA.subjects, emptyB.subjects), isTrue);
    expect(
      identical(
        emptyA.frameTimestampsMs,
        emptyB.frameTimestampsMs,
      ),
      isTrue,
    );
    expect(identical(emptyA.frameSubjects, emptyB.frameSubjects), isTrue);
    expect(
      identical(sampleA.frameSubjects.single, const <String, double>{}),
      isTrue,
    );

    for (var i = 0; i < 500; i++) {
      buildA();
      buildB();
    }
    var checksum = 0;
    var stopwatch = Stopwatch()..start();
    for (var i = 0; i < batchA; i++) {
      checksum += buildA().frameSubjects.length;
    }
    stopwatch.stop();
    expect(checksum, batchA);
    final nsPerOpA = stopwatch.elapsedMicroseconds * 1000 / batchA;
    print(
      'description n=1 default x$batchA '
      'totalUs=${stopwatch.elapsedMicroseconds} '
      'ns/op=${nsPerOpA.toStringAsFixed(1)}',
    );

    checksum = 0;
    stopwatch = Stopwatch()..start();
    for (var i = 0; i < batchB; i++) {
      final built = buildB();
      checksum += built.frameSubjects.length + built.frameTimestampsMs.length;
    }
    stopwatch.stop();
    expect(checksum, batchB * 24);
    final nsPerOpB = stopwatch.elapsedMicroseconds * 1000 / batchB;
    print(
      'description n=12 explicit x$batchB '
      'totalUs=${stopwatch.elapsedMicroseconds} '
      'ns/op=${nsPerOpB.toStringAsFixed(1)}',
    );
  });
}

Future<({int elapsedMs, int evaluations})> _runSchedulerWorkload(
  int taskCount,
  int constantFactor, {
  bool warmup = false,
}) async {
  final scheduler = MediaAnalysisInferenceScheduler();
  final gate = Completer<void>();
  var evaluations = 0;
  var current = 0;
  var peak = 0;
  final order = <int>[];
  final gateFuture = scheduler.run<int>(
    priority: () => MediaAnalysisPriority.background,
    cancellation: _TestCancellation(),
    action: () async {
      await gate.future;
      return -1;
    },
  );
  final futures = <Future<int>>[];
  for (var i = 0; i < taskCount; i++) {
    final isForeground = i.isEven;
    futures.add(
      scheduler.run<int>(
        priority: () {
          evaluations++;
          return isForeground
              ? MediaAnalysisPriority.foreground
              : MediaAnalysisPriority.background;
        },
        cancellation: _TestCancellation(),
        action: () async {
          current++;
          if (current > peak) {
            peak = current;
          }
          await Future<void>.delayed(Duration.zero);
          order.add(i);
          current--;
          return i;
        },
      ),
    );
  }
  final stopwatch = Stopwatch()..start();
  gate.complete();
  final results = await Future.wait(<Future<int>>[gateFuture, ...futures]);
  stopwatch.stop();

  expect(results.first, -1);
  expect(results.sublist(1), hasLength(taskCount));
  for (var i = 0; i < taskCount; i++) {
    expect(results[i + 1], i);
  }
  // Foreground tasks were enqueued alongside background tasks behind the
  // gate; every foreground index must dispatch before any background index.
  var lastForegroundPosition = -1;
  var firstBackgroundPosition = order.length;
  for (var position = 0; position < order.length; position++) {
    if (order[position].isEven) {
      lastForegroundPosition = position;
    } else {
      firstBackgroundPosition = firstBackgroundPosition == order.length
          ? position
          : firstBackgroundPosition;
    }
  }
  expect(lastForegroundPosition, greaterThanOrEqualTo(0));
  expect(firstBackgroundPosition, greaterThanOrEqualTo(0));
  expect(lastForegroundPosition, lessThan(firstBackgroundPosition));
  expect(peak, 1);
  expect(current, 0);
  // Single linear pass per dispatch: at most one evaluation per queued task
  // per dispatch; bursty total bounded by N(N+1)/2 <= N * constantFactor.
  expect(evaluations, lessThanOrEqualTo(taskCount * constantFactor));
  expect(evaluations, greaterThanOrEqualTo(taskCount));
  if (!warmup) {
    // Measurement runs keep the same assertions; timing is reported only.
  }
  return (elapsedMs: stopwatch.elapsedMilliseconds, evaluations: evaluations);
}

MediaAnalysisRepositoryImpl _repository(
  Directory root,
  _FakeNativeBridge native, {
  MediaAnalysisProjectionSink? projectionSink,
  MediaAnalysisProjectionIdentityResolver? projectionIdentityResolver,
  MediaAnalysisInferenceScheduler? scheduler,
  MediaAnalysisFileMetadataReader? metadataReader,
  MediaAnalysisCache? cache,
  int maximumEntries = 32,
}) => MediaAnalysisRepositoryImpl(
  nativeBridge: native,
  cache:
      cache ??
      SimilarMediaCacheStore(
        rootDirectory: root,
        maximumEntries: maximumEntries,
      ),
  metadataReader: metadataReader ?? const LocalSimilarMediaFileMetadataReader(),
  projectionSink: projectionSink,
  projectionIdentityResolver: projectionIdentityResolver,
  scheduler: scheduler ?? MediaAnalysisInferenceScheduler(),
);

MediaAnalysisRequest _request(
  String path, {
  bool retryFailed = false,
  bool requireProjectionPersistence = false,
  MediaType mediaType = MediaType.image,
  String? bookmarkData,
  int? timestampMs,
  int? cacheGeneration,
  bool Function()? isStillCurrent,
}) => _requestFull(
  path,
  retryFailed: retryFailed,
  requireProjectionPersistence: requireProjectionPersistence,
  mediaType: mediaType,
  bookmarkData: bookmarkData,
  timestampMs: timestampMs,
  cacheGeneration: cacheGeneration,
  isStillCurrent: isStillCurrent,
);

MediaAnalysisRequest _requestFull(
  String path, {
  String profileId = 'profile-1',
  MediaType mediaType = MediaType.image,
  String recipe = 'recipe-1',
  String? bookmarkData,
  int? timestampMs,
  String? assetId = 'asset-1',
  String? mediaId = 'media-1',
  String? revision = 'revision-1',
  bool retryFailed = false,
  bool requireProjectionPersistence = false,
  int? cacheGeneration,
  bool Function()? isStillCurrent,
}) => MediaAnalysisRequest(
  profileId: profileId,
  path: path,
  mediaType: mediaType,
  recipe: recipe,
  bookmarkData: bookmarkData,
  timestampMs: timestampMs,
  assetId: assetId,
  mediaId: mediaId,
  revision: revision,
  retryFailed: retryFailed,
  requireProjectionPersistence: requireProjectionPersistence,
  cacheGeneration: cacheGeneration,
  isStillCurrent: isStillCurrent,
);

class _CountingMetadataReader implements MediaAnalysisFileMetadataReader {
  _CountingMetadataReader(this.delegate);

  final MediaAnalysisFileMetadataReader delegate;
  int reads = 0;

  @override
  Future<MediaAnalysisFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) {
    reads++;
    return delegate.read(path: path, bookmarkData: bookmarkData);
  }
}

class _CountingCache implements MediaAnalysisCache {
  _CountingCache(this.delegate);

  final MediaAnalysisCache delegate;
  int descriptionReads = 0;
  int failureReads = 0;

  @override
  String? get storageWarning => delegate.storageWarning;

  @override
  Future<MediaAnalysisCachedDescription?> readDescription({
    required String profileId,
    required String path,
    required String fingerprint,
    int? timestampMs,
    String? recipe,
  }) {
    descriptionReads++;
    return delegate.readDescription(
      profileId: profileId,
      path: path,
      fingerprint: fingerprint,
      timestampMs: timestampMs,
      recipe: recipe,
    );
  }

  @override
  Future<MediaAnalysisCachedFailure?> readFailure({
    required String profileId,
    required String path,
    required String fingerprint,
    int? timestampMs,
    String? recipe,
  }) {
    failureReads++;
    return delegate.readFailure(
      profileId: profileId,
      path: path,
      fingerprint: fingerprint,
      timestampMs: timestampMs,
      recipe: recipe,
    );
  }

  @override
  Future<void> writeDescription({
    required String profileId,
    required MediaAnalysisCachedDescription description,
    int? expectedGeneration,
    bool Function()? isStillValid,
  }) => delegate.writeDescription(
    profileId: profileId,
    description: description,
    expectedGeneration: expectedGeneration,
    isStillValid: isStillValid,
  );

  @override
  Future<void> writeFailure({
    required String profileId,
    required MediaAnalysisCachedFailure failure,
    int? expectedGeneration,
    bool Function()? isStillValid,
  }) => delegate.writeFailure(
    profileId: profileId,
    failure: failure,
    expectedGeneration: expectedGeneration,
    isStillValid: isStillValid,
  );
}

class _FakeNativeBridge implements MediaAnalysisNativeBridge {
  int describeCount = 0;
  int cancelCount = 0;
  bool fail = false;
  bool holdDescription = false;
  Duration latency = Duration.zero;
  final List<({MediaType mediaType, String? bookmarkData})> requests = [];
  final Completer<void> started = Completer<void>();
  Completer<MediaAnalysisDescription>? _held;

  @override
  Future<MediaAnalysisDescription> describeMedia({
    required String requestId,
    required String path,
    required MediaType mediaType,
    String? bookmarkData,
    int? timestampMs,
  }) async {
    describeCount++;
    requests.add((mediaType: mediaType, bookmarkData: bookmarkData));
    if (latency != Duration.zero) {
      await Future<void>.delayed(latency);
    }
    if (holdDescription) {
      if (!started.isCompleted) {
        started.complete();
      }
      _held ??= Completer<MediaAnalysisDescription>();
      return _held!.future;
    }
    if (fail) {
      throw StateError('Vision unavailable');
    }
    return _descriptionValue();
  }

  @override
  Future<void> cancel(String requestId) async {
    cancelCount++;
  }

  void completeDescription() {
    if (_held != null && !_held!.isCompleted) {
      _held!.complete(_descriptionValue());
    }
  }
}

class _FakeProjectionSink implements MediaAnalysisProjectionSink {
  final List<MediaAnalysisProjection> projections = <MediaAnalysisProjection>[];
  bool fail = false;
  int failuresRemaining = 0;
  int upsertAttempts = 0;

  @override
  Future<void> upsert(MediaAnalysisProjection projection) async {
    upsertAttempts++;
    if (failuresRemaining > 0) {
      failuresRemaining--;
      throw StateError('Projection persistence temporarily unavailable');
    }
    if (fail) {
      throw StateError('Projection persistence unavailable');
    }
    projections.add(projection);
  }
}

class _CancellingSink implements MediaAnalysisProjectionSink {
  _CancellingSink(this.cancellation, {required this.cancelAfter});

  final _TestCancellation cancellation;
  final int cancelAfter;
  final List<MediaAnalysisProjection> projections = <MediaAnalysisProjection>[];
  int upsertAttempts = 0;

  @override
  Future<void> upsert(MediaAnalysisProjection projection) async {
    upsertAttempts++;
    projections.add(projection);
    if (upsertAttempts >= cancelAfter && !cancellation.isCancelled) {
      cancellation.cancel();
    }
  }
}

class _TestCancellation implements MediaAnalysisCancellation {
  bool _isCancelled = false;
  final Set<void Function()> _listeners = <void Function()>{};

  @override
  bool get isCancelled => _isCancelled;

  @override
  void Function() addListener(void Function() listener) {
    if (_isCancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void cancel() {
    if (_isCancelled) {
      return;
    }
    _isCancelled = true;
    final listeners = List<void Function()>.from(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }
}

MediaAnalysisDescription _descriptionValue() => MediaAnalysisDescription(
  recipe: 'recipe-1',
  visualDescriptors: <Uint8List>[
    Uint8List.fromList(<int>[1, 2, 3]),
  ],
  subjects: const <String, double>{'cat': .9},
  frameTimestampsMs: const <int?>[1200],
  frameSubjects: const <Map<String, double>>[
    <String, double>{'cat': .9},
  ],
);
