import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/media_library/domain/entities/directory_entity.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/directory_repository.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';
import 'package:media_fast_view/features/similar_media/data/repositories/similar_media_repository_impl.dart';
import 'package:media_fast_view/features/similar_media/data/services/native_similar_media_bridge.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_cache_store.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_file_metadata_reader.dart';
import 'package:media_fast_view/features/similar_media/data/services/similar_media_history_store.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_descriptor.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_history_snapshot.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_issue.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_match.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_mode.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_query.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_search_result.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_source.dart';
import 'package:media_fast_view/features/similar_media/domain/entities/similar_media_update.dart';
import 'package:uuid/uuid.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'resolves bookmarks, excludes source, and publishes each candidate',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-repository-');
      addTearDown(() => root.delete(recursive: true));
      final source = _source('/tmp/similar-library/source.jpg');
      final candidate = _media(
        'candidate',
        '/tmp/similar-library/candidate.jpg',
      );
      final native = _FakeNativeBridge();
      final repository = _repository(root, native, <MediaEntity>[
        _media('source', source.path),
        candidate,
      ]);
      final updates = <SimilarMediaUpdateCapture>[];

      final result = await repository.search(
        SimilarMediaQuery(
          source: SimilarMediaSource(media: source),
          mode: SimilarMediaMode.visual,
        ),
        onUpdate: (update) => updates.add(
          SimilarMediaUpdateCapture(
            path: update.progress.currentMediaPath,
            processed: update.progress.processed,
            total: update.progress.total,
          ),
        ),
      );

      expect(result.issues, isEmpty);
      expect(result.matches, hasLength(1));
      expect(result.query.source.media.bookmarkData, 'library-bookmark');
      expect(result.matches.single.media.bookmarkData, 'library-bookmark');
      expect(native.describedPaths, <String>[source.path, candidate.path]);
      expect(updates.first.path, candidate.path);
      expect(updates.last.processed, 1);
      expect(updates.last.total, 1);
    },
  );

  test('suppresses a cached native failure until explicit retry', () async {
    final root = await Directory.systemTemp.createTemp(
      'similar-repository-failure-',
    );
    addTearDown(() => root.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final candidate = _media('candidate', '/tmp/similar-library/candidate.jpg');
    final native = _FakeNativeBridge()..failCandidate = true;
    final repository = _repository(root, native, <MediaEntity>[candidate]);
    final query = SimilarMediaQuery(
      source: SimilarMediaSource(media: source),
      mode: SimilarMediaMode.visual,
    );

    final first = await repository.search(query);
    expect(first.matches, isEmpty);
    expect(first.issues.single.mediaId, candidate.id);
    expect(first.issues.single.nativeErrorDomain, 'Vision');

    final suppressed = await repository.search(query);
    expect(suppressed.issues.single.wasPreviouslySuppressed, isTrue);
    expect(suppressed.issues.single.isNew, isFalse);
    expect(suppressed.issues.single.nativeErrorCode, 42);

    native.failCandidate = false;
    final recovered = await repository.search(query, retryFailed: true);
    expect(recovered.issues, isEmpty);
    expect(recovered.matches, hasLength(1));
  });

  test('reports a visual comparison failure as one operation issue', () async {
    final root = await Directory.systemTemp.createTemp(
      'similar-repository-compare-',
    );
    addTearDown(() => root.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final first = _media('candidate-1', '/tmp/similar-library/one.jpg');
    final second = _media('candidate-2', '/tmp/similar-library/two.jpg');
    final native = _FakeNativeBridge()..failComparison = true;
    final repository = _repository(root, native, <MediaEntity>[first, second]);

    final result = await repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
    );

    expect(result.issues, hasLength(1));
    expect(result.issues.single.isOperationIssue, isTrue);
    expect(result.issues.single.mediaId, isNull);
    expect(native.describedPaths, <String>[source.path, first.path]);
  });

  test(
    'uses current tempfile metadata and reuses unchanged cached analysis',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'similar-current-cache-',
      );
      final files = await _createMediaFiles(root);
      addTearDown(() => root.delete(recursive: true));
      final source = _source(files.source.path, size: 1);
      final candidate = _media('candidate', files.candidate.path, size: 1);
      final native = _FakeNativeBridge();
      final repository = _repository(root, native, <MediaEntity>[
        _media('source', source.path, size: 1),
        candidate,
      ], metadataReader: const LocalSimilarMediaFileMetadataReader());
      final query = SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      );

      final first = await repository.search(query);
      expect(first.issues, isEmpty);
      expect(first.query.source.media.size, files.sourceStat.size);
      expect(first.matches.single.media.size, files.candidateStat.size);
      expect(native.describedPaths, <String>[source.path, candidate.path]);

      native.describedPaths.clear();
      final second = await repository.search(query);
      expect(second.issues, isEmpty);
      expect(second.matches.single.media.size, files.candidateStat.size);
      expect(native.describedPaths, isEmpty);
    },
  );

  test('replaced source and candidate do not reuse old fingerprints', () async {
    final root = await Directory.systemTemp.createTemp('similar-replaced-');
    final files = await _createMediaFiles(root);
    addTearDown(() => root.delete(recursive: true));
    final source = _source(files.source.path, size: 1);
    final candidate = _media('candidate', files.candidate.path, size: 1);
    final native = _FakeNativeBridge();
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path, size: 1),
      candidate,
    ], metadataReader: const LocalSimilarMediaFileMetadataReader());
    final query = SimilarMediaQuery(
      source: SimilarMediaSource(media: source),
      mode: SimilarMediaMode.visual,
    );

    await repository.search(query);
    native.describedPaths.clear();
    await files.source.writeAsString('source replaced with new bytes');
    await files.candidate.writeAsString('candidate replaced with new bytes');
    final replacementSourceStat = await files.source.stat();
    final replacementCandidateStat = await files.candidate.stat();

    final result = await repository.search(query);
    expect(result.issues, isEmpty);
    expect(result.query.source.media.size, replacementSourceStat.size);
    expect(result.matches.single.media.size, replacementCandidateStat.size);
    expect(
      native.describedPaths,
      containsAll(<String>[files.source.path, files.candidate.path]),
    );
  });

  test('replaced media bypasses a stale suppressed failure', () async {
    final root = await Directory.systemTemp.createTemp(
      'similar-failure-replaced-',
    );
    final files = await _createMediaFiles(root);
    addTearDown(() => root.delete(recursive: true));
    final source = _source(files.source.path);
    final candidate = _media('candidate', files.candidate.path);
    final native = _FakeNativeBridge()..failCandidate = true;
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path),
      candidate,
    ], metadataReader: const LocalSimilarMediaFileMetadataReader());
    final query = SimilarMediaQuery(
      source: SimilarMediaSource(media: source),
      mode: SimilarMediaMode.visual,
    );

    final first = await repository.search(query);
    expect(first.matches, isEmpty);
    await files.candidate.writeAsString('candidate replacement');
    native.failCandidate = false;

    final recovered = await repository.search(query);
    expect(recovered.issues, isEmpty);
    expect(recovered.matches, hasLength(1));
  });

  test('deleting a cached candidate produces an actionable issue', () async {
    final root = await Directory.systemTemp.createTemp('similar-deleted-');
    final files = await _createMediaFiles(root);
    addTearDown(() => root.delete(recursive: true));
    final source = _source(files.source.path);
    final candidate = _media('candidate', files.candidate.path);
    final native = _FakeNativeBridge();
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path),
      candidate,
    ], metadataReader: const LocalSimilarMediaFileMetadataReader());
    final query = SimilarMediaQuery(
      source: SimilarMediaSource(media: source),
      mode: SimilarMediaMode.visual,
    );
    await repository.search(query);
    await files.candidate.delete();
    native.describedPaths.clear();

    final result = await repository.search(query);
    expect(result.matches, isEmpty);
    expect(result.issues, hasLength(1));
    expect(result.issues.single.kind, SimilarMediaIssueKind.sourceUnavailable);
    expect(result.issues.single.mediaId, candidate.id);
    expect(result.issues.single.message, contains('no longer available'));
    expect(native.describedPaths, isEmpty);
  });

  test('cancellation after metadata read does not start native work', () async {
    final root = await Directory.systemTemp.createTemp('similar-cancel-meta-');
    final files = await _createMediaFiles(root);
    addTearDown(() => root.delete(recursive: true));
    final metadataReader = _DelayedMetadataReader(
      size: (await files.source.stat()).size,
      lastModified: (await files.source.stat()).modified,
    );
    final native = _FakeNativeBridge();
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', files.source.path),
    ], metadataReader: metadataReader);
    final cancellation = DuplicateScanCancellation();
    final search = repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: _source(files.source.path)),
        mode: SimilarMediaMode.visual,
      ),
      cancellation: cancellation,
    );
    await metadataReader.started.future;
    cancellation.cancel();
    metadataReader.release();

    final result = await search;
    expect(result.progress.isCancelled, isTrue);
    expect(native.describedPaths, isEmpty);
    expect(metadataReader.activeLeases, 0);
  });

  test(
    'security-scoped metadata access is balanced on success and missing files',
    () async {
      if (!Platform.isMacOS) {
        return;
      }
      final root = await Directory.systemTemp.createTemp('similar-bookmark-');
      final files = await _createMediaFiles(root);
      addTearDown(() => root.delete(recursive: true));
      var starts = 0;
      var stops = 0;
      const channel = MethodChannel('com.joaquinmx.media_fast_view/bookmarks');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'startAccessingBookmark') {
              starts++;
              return files.source.path;
            }
            if (call.method == 'stopAccessingBookmark') {
              stops++;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      const reader = LocalSimilarMediaFileMetadataReader();

      expect(
        await reader.read(path: files.source.path, bookmarkData: 'bookmark'),
        isNotNull,
      );
      expect(
        await reader.read(
          path: '${root.path}/deleted.jpg',
          bookmarkData: 'bookmark',
        ),
        isNull,
      );
      expect(await reader.read(path: root.path), isNull);
      expect(starts, 2);
      expect(stops, 2);
    },
  );

  test('successful search emits exactly N+1 merged updates', () async {
    final root = await Directory.systemTemp.createTemp('similar-merged-');
    addTearDown(() => root.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final first = _media('c1', '/tmp/similar-library/one.jpg');
    final second = _media('c2', '/tmp/similar-library/two.jpg');
    final third = _media('c3', '/tmp/similar-library/three.jpg');
    final native = _FakeNativeBridge();
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path),
      first,
      second,
      third,
    ]);
    final updates = <SimilarMediaUpdate>[];

    final result = await repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
      onUpdate: updates.add,
    );

    expect(result.issues, isEmpty);
    expect(result.matches, hasLength(3));
    expect(updates, hasLength(4));
    expect(updates[0].progress.processed, 0);
    expect(updates[0].progress.total, 3);
    expect(updates[0].progress.currentMediaPath, first.path);
    expect(updates[0].match, isNull);
    expect(updates[0].issue, isNull);
    expect(updates[1].progress.processed, 1);
    expect(updates[1].progress.currentMediaPath, second.path);
    expect(updates[1].match, isNotNull);
    expect(updates[1].match!.media.id, first.id);
    expect(updates[2].progress.processed, 2);
    expect(updates[2].progress.currentMediaPath, third.path);
    expect(updates[2].match!.media.id, second.id);
    expect(updates[3].progress.processed, 3);
    expect(updates[3].progress.total, 3);
    expect(updates[3].progress.currentMediaPath, isNull);
    expect(updates[3].progress.currentMediaId, isNull);
    expect(updates[3].match!.media.id, third.id);
    expect(result.progress.processed, 3);
    expect(result.progress.currentMediaPath, isNull);
    expect(result.progress.isComplete, isTrue);
  });

  test('empty library and source failure emit zero callbacks', () async {
    final emptyRoot = await Directory.systemTemp.createTemp('similar-empty-');
    addTearDown(() => emptyRoot.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final repository = _repository(
      emptyRoot,
      _FakeNativeBridge(),
      <MediaEntity>[_media('source', source.path)],
    );
    var calls = 0;
    final empty = await repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
      onUpdate: (_) => calls++,
    );
    expect(empty.matches, isEmpty);
    expect(calls, 0);

    final failingRoot = await Directory.systemTemp.createTemp(
      'similar-sourcefail-',
    );
    addTearDown(() => failingRoot.delete(recursive: true));
    final failingNative = _FakeNativeBridge()..failSource = true;
    final failingRepository = _repository(
      failingRoot,
      failingNative,
      <MediaEntity>[_media('c1', '/tmp/similar-library/one.jpg')],
    );
    calls = 0;
    final failed = await failingRepository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
      onUpdate: (_) => calls++,
    );
    expect(failed.issues, hasLength(1));
    expect(calls, 0);
  });

  test('bounded ranking keeps smallest with earlier cutoff wins', () async {
    final root = await Directory.systemTemp.createTemp('similar-bounded-');
    addTearDown(() => root.delete(recursive: true));
    MediaEntity media(String id, String name) =>
        _media(id, '/tmp/similar-library/$name.jpg');
    Future<SimilarMediaRepositoryImpl> repoWith(
      _FakeNativeBridge native,
      List<MediaEntity> candidates,
    ) async {
      final source = _source('/tmp/similar-library/source.jpg');
      return _repository(root, native, <MediaEntity>[
        _media('source', source.path),
        ...candidates,
      ]);
    }

    // Heterogeneous ranking, limit 100 keeps all ascending.
    final source = _source('/tmp/similar-library/source.jpg');
    final a = media('a', 'a');
    final b = media('b', 'b');
    final c = media('c', 'c');
    final nativeAll = _FakeNativeBridge()
      ..nextDistances.addAll(<double>[0.5, 0.1, 0.3]);
    final repoAll = await repoWith(nativeAll, <MediaEntity>[a, b, c]);
    final all = await repoAll.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
        resultLimit: 100,
      ),
    );
    expect(all.matches.map((m) => m.distance).toList(), [0.1, 0.3, 0.5]);
    expect(all.matches.map((m) => m.media.id).toList(), ['b', 'c', 'a']);

    // Limit 1 keeps only the smallest but deltas still report every match.
    final nativeTop1 = _FakeNativeBridge()
      ..nextDistances.addAll(<double>[0.5, 0.2, 0.3]);
    final repoTop1 = await repoWith(nativeTop1, <MediaEntity>[a, b, c]);
    final updates = <SimilarMediaUpdate>[];
    final top1 = await repoTop1.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
        resultLimit: 1,
      ),
      onUpdate: updates.add,
    );
    expect(top1.matches, hasLength(1));
    expect(top1.matches.single.media.id, 'b');
    expect(top1.matches.single.distance, 0.2);
    expect(updates, hasLength(4));
    expect(updates[1].match!.distance, 0.5);
    expect(updates[2].match!.distance, 0.2);
    expect(updates[3].match!.distance, 0.3);

    // Cutoff tie with limit 1 prefers the earlier-discovered candidate.
    final nativeTie = _FakeNativeBridge()
      ..nextDistances.addAll(<double>[0.2, 0.2]);
    final repoTie = await repoWith(nativeTie, <MediaEntity>[a, b]);
    final tied = await repoTie.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
        resultLimit: 1,
      ),
    );
    expect(tied.matches, hasLength(1));
    expect(tied.matches.single.media.id, 'a');
  });

  test('immutable snapshots are reused when contents do not change', () async {
    final root = await Directory.systemTemp.createTemp('similar-snapshot-');
    addTearDown(() => root.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final miss = _media('miss', '/tmp/similar-library/miss.jpg');
    final hit = _media('hit', '/tmp/similar-library/hit.jpg');
    final native = _FakeNativeBridge()
      ..subjectByPath[source.path] = const {'cat': 0.9}
      ..subjectByPath[miss.path] = const {'tree': 0.9}
      ..subjectByPath[hit.path] = const {'cat': 0.9};
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path),
      miss,
      hit,
    ]);
    final updates = <SimilarMediaUpdate>[];

    final result = await repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.subject,
      ),
      onUpdate: updates.add,
    );

    expect(result.matches, hasLength(1));
    expect(result.matches.single.media.id, 'hit');
    expect(updates, hasLength(3));
    // Miss produced neither match nor issue: snapshots reused by identity.
    expect(identical(updates[0].matches, updates[1].matches), isTrue);
    expect(identical(updates[0].issues, updates[1].issues), isTrue);
    expect(updates[1].match, isNull);
    expect(updates[1].issue, isNull);
    // Hit changed matches but not issues.
    expect(identical(updates[1].matches, updates[2].matches), isFalse);
    expect(identical(updates[1].issues, updates[2].issues), isTrue);
    expect(updates[2].match!.media.id, 'hit');
  });

  test('next item is visible while native work is blocked', () async {
    final root = await Directory.systemTemp.createTemp('similar-blocked-');
    addTearDown(() => root.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final first = _media('c1', '/tmp/similar-library/one.jpg');
    final second = _media('c2', '/tmp/similar-library/two.jpg');
    final gate = Completer<void>();
    final native = _FakeNativeBridge()..describeGates[second.path] = gate;
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path),
      first,
      second,
    ]);
    final updates = <SimilarMediaUpdate>[];
    final pending = repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
      onUpdate: updates.add,
    );
    // Wait for the first completion, which must already advertise the next
    // candidate even though its native work is still blocked.
    for (var i = 0; i < 200 && updates.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(updates.length, greaterThanOrEqualTo(2));
    expect(updates[0].progress.currentMediaPath, first.path);
    expect(updates[1].progress.processed, 1);
    expect(updates[1].progress.currentMediaPath, second.path);
    expect(updates[1].match!.media.id, first.id);
    gate.complete();
    final result = await pending;
    expect(result.matches, hasLength(2));
    expect(updates, hasLength(3));
    expect(updates[2].progress.processed, 2);
    expect(updates[2].progress.currentMediaPath, isNull);
  });

  test('callback-triggered cancellation stops without fabrication', () async {
    final root = await Directory.systemTemp.createTemp('similar-cancelcb-');
    addTearDown(() => root.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final first = _media('c1', '/tmp/similar-library/one.jpg');
    final second = _media('c2', '/tmp/similar-library/two.jpg');
    final third = _media('c3', '/tmp/similar-library/three.jpg');
    final native = _FakeNativeBridge();
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path),
      first,
      second,
      third,
    ]);
    final cancellation = DuplicateScanCancellation();
    final updates = <SimilarMediaUpdate>[];

    final result = await repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
      cancellation: cancellation,
      onUpdate: (update) {
        updates.add(update);
        if (update.progress.processed == 1) {
          cancellation.cancel();
        }
      },
    );

    expect(result.progress.isCancelled, isTrue);
    expect(result.progress.processed, 1);
    expect(result.progress.currentMediaPath, isNull);
    // One initial plus one completion; cancellation fabricates no further
    // completion for the unprocessed candidates.
    expect(updates, hasLength(2));
    expect(updates[0].progress.processed, 0);
    expect(updates[1].progress.processed, 1);
    expect(updates[1].match!.media.id, first.id);
    expect(native.describedPaths, [source.path, first.path]);
  });

  test('fatal comparison failure retains the failed item', () async {
    final root = await Directory.systemTemp.createTemp('similar-fatal-');
    addTearDown(() => root.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final first = _media('c1', '/tmp/similar-library/one.jpg');
    final second = _media('c2', '/tmp/similar-library/two.jpg');
    final native = _FakeNativeBridge()..failComparison = true;
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path),
      first,
      second,
    ]);
    final updates = <SimilarMediaUpdate>[];

    final result = await repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
      onUpdate: updates.add,
    );

    expect(result.issues, hasLength(1));
    expect(result.issues.single.isOperationIssue, isTrue);
    expect(result.progress.processed, 1);
    expect(result.progress.isComplete, isFalse);
    expect(result.progress.isCancelled, isFalse);
    expect(result.progress.currentMediaPath, isNull);
    expect(native.describedPaths, <String>[source.path, first.path]);
    // Initial plus one fatal completion that retains the failed candidate
    // instead of advancing to the next item.
    expect(updates, hasLength(2));
    expect(updates[0].progress.currentMediaPath, first.path);
    expect(updates[1].progress.processed, 1);
    expect(updates[1].progress.currentMediaPath, first.path);
    expect(updates[1].match, isNull);
    expect(updates[1].issue, isNotNull);
  });

  test(
    'operation failure keeps enumeration total without claiming completion',
    () async {
      final sourceRoot = await Directory.systemTemp.createTemp(
        'similar-opfail-source-',
      );
      addTearDown(() => sourceRoot.delete(recursive: true));
      final source = _source('/tmp/similar-library/source.jpg');
      final candidate = _media('c1', '/tmp/similar-library/one.jpg');
      final failingNative = _FakeNativeBridge()..failSource = true;
      final failingRepository = _repository(
        sourceRoot,
        failingNative,
        <MediaEntity>[_media('source', source.path), candidate],
      );

      final failed = await failingRepository.search(
        SimilarMediaQuery(
          source: SimilarMediaSource(media: source),
          mode: SimilarMediaMode.visual,
        ),
      );

      expect(failed.issues, hasLength(1));
      expect(failed.issues.single.isOperationIssue, isTrue);
      expect(failed.progress.processed, 0);
      expect(failed.progress.total, 1);
      expect(failed.progress.isComplete, isFalse);
      expect(failed.progress.isCancelled, isFalse);

      final enumRoot = await Directory.systemTemp.createTemp(
        'similar-opfail-enum-',
      );
      addTearDown(() => enumRoot.delete(recursive: true));
      final enumRepository = SimilarMediaRepositoryImpl(
        profileId: 'profile-a',
        mediaRepository: _ThrowingMediaRepository(),
        directoryRepository: _FakeDirectoryRepository(
          const <DirectoryEntity>[],
        ),
        nativeBridge: _FakeNativeBridge(),
        cacheStore: SimilarMediaCacheStore(rootDirectory: enumRoot),
        historyStore: SimilarMediaHistoryStore(rootDirectory: enumRoot),
        metadataReader: _FakeMetadataReader(const <MediaEntity>[]),
      );

      final enumFailed = await enumRepository.search(
        SimilarMediaQuery(
          source: SimilarMediaSource(media: source),
          mode: SimilarMediaMode.visual,
        ),
      );

      expect(enumFailed.issues, hasLength(1));
      expect(enumFailed.progress.processed, 0);
      expect(enumFailed.progress.total, 0);
      expect(enumFailed.progress.isComplete, isFalse);
    },
  );

  test(
    'failure-heavy libraries retain first 100 issues plus a counted summary',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-issue-cap-');
      addTearDown(() => root.delete(recursive: true));
      final source = _source('/tmp/similar-library/source.jpg');
      final candidates = <MediaEntity>[
        for (var index = 0; index < 150; index++)
          _media('c$index', '/tmp/similar-library/candidate-$index.jpg'),
      ];
      final repository = _repository(
        root,
        _AlwaysFailCandidateBridge(),
        <MediaEntity>[_media('source', source.path), ...candidates],
      );
      final updates = <SimilarMediaUpdate>[];

      final result = await repository.search(
        SimilarMediaQuery(
          source: SimilarMediaSource(media: source),
          mode: SimilarMediaMode.visual,
        ),
        onUpdate: updates.add,
      );

      expect(result.matches, isEmpty);
      expect(result.issues, hasLength(101));
      expect(
        result.issues.take(100).map((issue) => issue.mediaId).toList(),
        <String>[for (var index = 0; index < 100; index++) 'c$index'],
      );
      final summary = result.issues.last;
      expect(summary.mediaId, isNotNull);
      expect(summary.message, contains('50'));
      expect(summary.message, contains('150'));
      // The retention note is not an operation failure: per-candidate
      // failures alone must not flip the run into hasOperationError.
      expect(result.hasOperationError, isFalse);
      expect(updates, hasLength(151));
      expect(updates.last.issues, hasLength(101));
      expect(updates.last.issue, isNotNull);
    },
  );

  test(
    'fatal comparison after a capped backlog survives with accurate counts',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-fatal-cap-');
      addTearDown(() => root.delete(recursive: true));
      final source = _source('/tmp/similar-library/source.jpg');
      const triggerPath = '/tmp/similar-library/trigger.jpg';
      final trigger = _media('trigger', triggerPath);
      final candidates = <MediaEntity>[
        for (var index = 0; index < 120; index++)
          _media('c$index', '/tmp/similar-library/candidate-$index.jpg'),
        trigger,
      ];
      final repository = _repository(
        root,
        _FatalAfterCapBridge(triggerPath),
        <MediaEntity>[_media('source', source.path), ...candidates],
      );

      final result = await repository.search(
        SimilarMediaQuery(
          source: SimilarMediaSource(media: source),
          mode: SimilarMediaMode.visual,
        ),
      );

      // The first 100 per-candidate notes are retained while the next 20
      // are omitted; the fatal then evicts the oldest note instead of being
      // dropped, keeping 100 retained (99 notes plus the fatal).
      expect(result.matches, isEmpty);
      expect(result.progress.isComplete, isFalse);
      expect(result.progress.isCancelled, isFalse);
      expect(result.issues, hasLength(101));
      final fatal = result.issues
          .where((issue) => issue.isOperationIssue)
          .toList();
      expect(fatal, hasLength(1));
      expect(fatal.single.kind, SimilarMediaIssueKind.nativeFailure);
      expect(
        fatal.single.message,
        contains('Could not compare visual descriptors'),
      );
      expect(result.hasOperationError, isTrue);
      final summary = result.issues.last;
      expect(summary.mediaId, 'omitted-issues-summary');
      expect(
        summary.message,
        '21 additional candidate issues omitted '
        '(showing first 100 of 121 total failures).',
      );
    },
  );

  test(
    'visual comparisons share one prefix, ordinal ids, and one listener',
    () async {
      final root = await Directory.systemTemp.createTemp('similar-oneprefix-');
      addTearDown(() => root.delete(recursive: true));
      final source = _source('/tmp/similar-library/source.jpg');
      final candidates = <MediaEntity>[
        _media('c1', '/tmp/similar-library/one.jpg'),
        _media('c2', '/tmp/similar-library/two.jpg'),
        _media('c3', '/tmp/similar-library/three.jpg'),
      ];
      final uuid = _CountingUuid();
      final cancellation = _CountingCancellation();
      final native = _RecordingCompareBridge();
      final repository = _repositoryWith(root, native, <MediaEntity>[
        _media('source', source.path),
        ...candidates,
      ], uuid: uuid);
      final updates = <SimilarMediaUpdate>[];

      final result = await repository.search(
        SimilarMediaQuery(
          source: SimilarMediaSource(media: source),
          mode: SimilarMediaMode.visual,
        ),
        cancellation: cancellation,
        onUpdate: updates.add,
      );

      expect(result.matches, hasLength(3));
      // Exactly one UUID prefix for the whole search, not one per comparison.
      expect(uuid.v4Calls, 1);
      expect(native.compareRequestIds, hasLength(3));
      final ids = native.compareRequestIds;
      expect(ids.toSet(), hasLength(3));
      final firstDash = ids.first.lastIndexOf('-');
      final prefix = ids.first.substring(0, firstDash);
      for (final id in ids) {
        expect(id.startsWith('$prefix-'), isTrue);
      }
      final ordinals = ids
          .map((id) => int.parse(id.substring(id.lastIndexOf('-') + 1)))
          .toList();
      expect(ordinals, [0, 1, 2]);
      // One search-local comparison listener; shared preparation keeps its
      // own per-prepare listeners (source + 3 candidates = 4), so the total
      // is 5 instead of the old 4 + 3. The comparison listener outlives each
      // prepare, giving a peak overlap of 2.
      expect(cancellation.addListenerCalls, 5);
      expect(cancellation.maxActiveListenerCount, 2);
      // All listeners removed after success.
      expect(cancellation.activeListenerCount, 0);
      // No native cancellation on the success path.
      expect(native.cancelRequestIds, isEmpty);
      // Exact N+1 publication still holds.
      expect(updates, hasLength(4));
      expect(updates[0].progress.currentMediaPath, candidates[0].path);
      expect(updates[3].progress.currentMediaPath, isNull);
    },
  );

  test('only the active comparison request is cancelled', () async {
    final root = await Directory.systemTemp.createTemp('similar-activeonly-');
    addTearDown(() => root.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final first = _media('c1', '/tmp/similar-library/one.jpg');
    final second = _media('c2', '/tmp/similar-library/two.jpg');
    final gate = Completer<void>();
    final native = _RecordingCompareBridge()..compareGate = gate.future;
    final uuid = _CountingUuid();
    final cancellation = _CountingCancellation();
    final repository = _repositoryWith(root, native, <MediaEntity>[
      _media('source', source.path),
      first,
      second,
    ], uuid: uuid);

    final pending = repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
      cancellation: cancellation,
    );
    for (var i = 0; i < 200 && native.compareRequestIds.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(native.compareRequestIds, hasLength(1));
    final activeId = native.compareRequestIds.single;
    cancellation.cancel();
    gate.complete();
    final result = await pending;

    expect(result.progress.isCancelled, isTrue);
    // The lone comparison listener cancelled exactly the in-flight id.
    expect(native.cancelRequestIds, [activeId]);
    expect(uuid.v4Calls, 1);
    // Listener removed even on the cancellation path.
    expect(cancellation.activeListenerCount, 0);
    // Late cancellation after the search targets nothing new: the search
    // future above already settled, so drain settled microtasks (bounded)
    // before asserting no further native cancel fires.
    native.cancelRequestIds.clear();
    cancellation.cancel();
    for (var i = 0; i < 10; i++) {
      await Future<void>.microtask(() {});
    }
    expect(native.cancelRequestIds, isEmpty);
  });

  test('concurrent searches use unique comparison ids', () async {
    final rootA = await Directory.systemTemp.createTemp('similar-conc-a-');
    addTearDown(() => rootA.delete(recursive: true));
    final rootB = await Directory.systemTemp.createTemp('similar-conc-b-');
    addTearDown(() => rootB.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final candidates = <MediaEntity>[
      _media('c1', '/tmp/similar-library/one.jpg'),
      _media('c2', '/tmp/similar-library/two.jpg'),
    ];
    final uuid = _CountingUuid();
    final nativeA = _RecordingCompareBridge();
    final nativeB = _RecordingCompareBridge();
    final repoA = _repositoryWith(rootA, nativeA, <MediaEntity>[
      _media('source', source.path),
      ...candidates,
    ], uuid: uuid);
    final repoB = _repositoryWith(rootB, nativeB, <MediaEntity>[
      _media('source', source.path),
      ...candidates,
    ], uuid: uuid);
    final query = SimilarMediaQuery(
      source: SimilarMediaSource(media: source),
      mode: SimilarMediaMode.visual,
    );

    final results = await Future.wait([
      repoA.search(query),
      repoB.search(query),
    ]);

    expect(results[0].matches, hasLength(2));
    expect(results[1].matches, hasLength(2));
    // One prefix per search.
    expect(uuid.v4Calls, 2);
    final allIds = [...nativeA.compareRequestIds, ...nativeB.compareRequestIds];
    expect(allIds, hasLength(4));
    expect(allIds.toSet(), hasLength(4));
    String prefixOf(String id) => id.substring(0, id.lastIndexOf('-'));
    expect(
      prefixOf(nativeA.compareRequestIds.first) ==
          prefixOf(nativeB.compareRequestIds.first),
      isFalse,
    );
  });

  test('subject mode and pre-comparison failures allocate no UUID', () async {
    // Subject mode never compares visually.
    final subjectRoot = await Directory.systemTemp.createTemp(
      'similar-nouuid-s-',
    );
    addTearDown(() => subjectRoot.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final miss = _media('miss', '/tmp/similar-library/miss.jpg');
    final hit = _media('hit', '/tmp/similar-library/hit.jpg');
    final subjectNative = _RecordingCompareBridge()
      ..subjectByPath[source.path] = const {'cat': 0.9}
      ..subjectByPath[miss.path] = const {'tree': 0.9}
      ..subjectByPath[hit.path] = const {'cat': 0.9};
    final subjectUuid = _CountingUuid();
    final subjectRepo = _repositoryWith(
      subjectRoot,
      subjectNative,
      <MediaEntity>[_media('source', source.path), miss, hit],
      uuid: subjectUuid,
    );
    final subjectResult = await subjectRepo.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.subject,
      ),
    );
    expect(subjectResult.matches, hasLength(1));
    expect(subjectUuid.v4Calls, 0);
    expect(subjectNative.compareRequestIds, isEmpty);

    // Candidate describe failure never reaches comparison.
    final failRoot = await Directory.systemTemp.createTemp('similar-nouuid-f-');
    addTearDown(() => failRoot.delete(recursive: true));
    final failNative = _RecordingCompareBridge()..failCandidate = true;
    final failUuid = _CountingUuid();
    final failRepo = _repositoryWith(failRoot, failNative, <MediaEntity>[
      _media('source', source.path),
      _media('candidate', '/tmp/similar-library/candidate.jpg'),
    ], uuid: failUuid);
    final failed = await failRepo.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
    );
    expect(failed.matches, isEmpty);
    expect(failed.issues, hasLength(1));
    expect(failUuid.v4Calls, 0);
    expect(failNative.compareRequestIds, isEmpty);

    // Source failure never reaches comparison.
    final sourceFailRoot = await Directory.systemTemp.createTemp(
      'similar-nouuid-src-',
    );
    addTearDown(() => sourceFailRoot.delete(recursive: true));
    final sourceFailNative = _RecordingCompareBridge()..failSource = true;
    final sourceFailUuid = _CountingUuid();
    final sourceFailRepo = _repositoryWith(
      sourceFailRoot,
      sourceFailNative,
      <MediaEntity>[_media('c1', '/tmp/similar-library/one.jpg')],
      uuid: sourceFailUuid,
    );
    final sourceFailed = await sourceFailRepo.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
    );
    expect(sourceFailed.issues, hasLength(1));
    expect(sourceFailUuid.v4Calls, 0);
    expect(sourceFailNative.compareRequestIds, isEmpty);

    // Pre-cancelled search never reaches comparison.
    final cancelRoot = await Directory.systemTemp.createTemp(
      'similar-nouuid-cancel-',
    );
    addTearDown(() => cancelRoot.delete(recursive: true));
    final cancelNative = _RecordingCompareBridge();
    final cancelUuid = _CountingUuid();
    final cancelRepo = _repositoryWith(cancelRoot, cancelNative, <MediaEntity>[
      _media('c1', '/tmp/similar-library/one.jpg'),
    ], uuid: cancelUuid);
    final cancellation = DuplicateScanCancellation()..cancel();
    final cancelled = await cancelRepo.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
      cancellation: cancellation,
    );
    expect(cancelled.progress.isCancelled, isTrue);
    expect(cancelUuid.v4Calls, 0);
    expect(cancelNative.compareRequestIds, isEmpty);
  });

  test('no-onUpdate searches produce equivalent terminal results', () async {
    Future<SimilarMediaSearchResult> runSearch({
      required String tag,
      required _FakeNativeBridge Function() nativeFactory,
      required void Function(SimilarMediaUpdate)? onUpdate,
      required List<SimilarMediaUpdate> sink,
    }) async {
      final root = await Directory.systemTemp.createTemp('similar-noupd-$tag-');
      addTearDown(() => root.delete(recursive: true));
      final source = _source('/tmp/similar-library/source.jpg');
      final repository = _repository(root, nativeFactory(), <MediaEntity>[
        _media('source', source.path),
        _media('c1', '/tmp/similar-library/one.jpg'),
        _media('c2', '/tmp/similar-library/two.jpg'),
        _media('c3', '/tmp/similar-library/three.jpg'),
      ]);
      if (onUpdate == null) {
        return repository.search(
          SimilarMediaQuery(
            source: SimilarMediaSource(media: source),
            mode: SimilarMediaMode.visual,
          ),
        );
      }
      return repository.search(
        SimilarMediaQuery(
          source: SimilarMediaSource(media: source),
          mode: SimilarMediaMode.visual,
        ),
        onUpdate: (update) => sink.add(update),
      );
    }

    // Success path: with vs without onUpdate.
    final withUpdates = <SimilarMediaUpdate>[];
    final withResult = await runSearch(
      tag: 'success-with',
      nativeFactory: _FakeNativeBridge.new,
      onUpdate: (_) {},
      sink: withUpdates,
    );
    final withoutResult = await runSearch(
      tag: 'success-without',
      nativeFactory: _FakeNativeBridge.new,
      onUpdate: null,
      sink: <SimilarMediaUpdate>[],
    );
    _expectEquivalentTerminals(withResult, withoutResult);
    expect(withUpdates, hasLength(4));

    // Fatal comparison path: with vs without onUpdate.
    final fatalWith = <SimilarMediaUpdate>[];
    final fatalWithResult = await runSearch(
      tag: 'fatal-with',
      nativeFactory: () => _FakeNativeBridge()..failComparison = true,
      onUpdate: (_) {},
      sink: fatalWith,
    );
    final fatalWithoutResult = await runSearch(
      tag: 'fatal-without',
      nativeFactory: () => _FakeNativeBridge()..failComparison = true,
      onUpdate: null,
      sink: <SimilarMediaUpdate>[],
    );
    _expectEquivalentTerminals(fatalWithResult, fatalWithoutResult);
    expect(fatalWith, hasLength(2));
    expect(fatalWithResult.progress.isComplete, isFalse);
  });

  test('unchanged metadata reuses the media instance', () async {
    final root = await Directory.systemTemp.createTemp('similar-reuse-');
    addTearDown(() => root.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final candidate = MediaEntity(
      id: 'candidate',
      path: '/tmp/similar-library/candidate.jpg',
      name: 'candidate.jpg',
      type: MediaType.image,
      size: 10,
      lastModified: DateTime(2026),
      tagIds: const <String>[],
      directoryId: 'library',
      bookmarkData: 'library-bookmark',
    );
    final native = _FakeNativeBridge();
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path),
      candidate,
    ]);

    final result = await repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.visual,
      ),
    );

    expect(result.matches, hasLength(1));
    expect(identical(result.matches.single.media, candidate), isTrue);
  });

  test('subject misses defer the media refresh copy', () async {
    final root = await Directory.systemTemp.createTemp('similar-defer-');
    addTearDown(() => root.delete(recursive: true));
    final source = _source('/tmp/similar-library/source.jpg');
    final miss = _CountingMedia(
      id: 'miss',
      path: '/tmp/similar-library/miss.jpg',
    );
    final hit = _CountingMedia(id: 'hit', path: '/tmp/similar-library/hit.jpg');
    final native = _FakeNativeBridge()
      ..subjectByPath[source.path] = const {'cat': 0.9}
      ..subjectByPath[miss.path] = const {'tree': 0.9}
      ..subjectByPath[hit.path] = const {'cat': 0.9};
    final repository = _repository(root, native, <MediaEntity>[
      _media('source', source.path),
      miss,
      hit,
    ]);

    final result = await repository.search(
      SimilarMediaQuery(
        source: SimilarMediaSource(media: source),
        mode: SimilarMediaMode.subject,
      ),
    );

    expect(result.matches, hasLength(1));
    expect(result.matches.single.media.id, 'hit');
    // Miss allocated no refresh copy; only the hit refreshed once.
    expect(miss.copyCount, 0);
    expect(hit.copyCount, 1);
  });
  test('subject merge omits zero-only labels with legacy parity', () async {
    // The one-pass bridge merge keeps exact `_mergeSubjects` parity
    // (`?? 0` + strict `>`): a label seen only at 0.0 stays out of the
    // aggregate subjects while per-frame vectors are preserved untouched.
    const channel = MethodChannel('media_fast_view/similar_media');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          return <String, dynamic>{
            'recipe': similarMediaNativeRecipe,
            'frames': <Map<String, dynamic>>[
              <String, dynamic>{
                'visualDescriptor': Uint8List.fromList([1, 2]),
                'subjects': <String, double>{'coast': 0.5, 'zero': 0.0},
              },
              <String, dynamic>{
                'visualDescriptor': Uint8List.fromList([3]),
                'subjects': <String, double>{'zero': 0.0},
              },
            ],
          };
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final bridge = NativeSimilarMediaBridge(channel: channel);

    final description = await bridge.describeMedia(
      requestId: 'zero-parity',
      path: '/clip.mp4',
      mediaType: MediaType.video,
    );

    expect(description.subjects, {'coast': 0.5});
    expect(description.subjects.containsKey('zero'), isFalse);
    expect(description.frameSubjects, [
      {'coast': 0.5, 'zero': 0.0},
      {'zero': 0.0},
    ]);
  });

  test('saveLastMode re-creates a history file removed externally', () async {
    final root = await Directory.systemTemp.createTemp(
      'similar-mode-recreate-',
    );
    addTearDown(() => root.delete(recursive: true));
    final store = SimilarMediaHistoryStore(rootDirectory: root);

    Future<bool> historyFileExists() async {
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File && entity.path.contains('history_')) {
          return true;
        }
      }
      return false;
    }

    await store.saveLastMode('profile-a', SimilarMediaMode.subject);
    expect(await store.loadLastMode('profile-a'), SimilarMediaMode.subject);
    expect(await historyFileExists(), isTrue);

    // External removal (user data wipe, restore): the in-memory mode still
    // matches the persisted one, but the suppression skip stats the file
    // first and must flush again instead of skipping.
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is File && entity.path.contains('history_')) {
        await entity.delete();
      }
    }
    expect(await historyFileExists(), isFalse);

    await store.saveLastMode('profile-a', SimilarMediaMode.subject);
    expect(await historyFileExists(), isTrue);
    expect(await store.loadLastMode('profile-a'), SimilarMediaMode.subject);
    final reopened = SimilarMediaHistoryStore(rootDirectory: root);
    expect(await reopened.loadLastMode('profile-a'), SimilarMediaMode.subject);
  });

  test(
    'metadata IO failures surface the access detail instead of vanishing',
    () async {
      // No File.stat error is triggerable on this platform (missing,
      // permission-denied, overlong, and mis-typed paths all report a
      // FileSystemEntityType instead of throwing), so the genuine failure is
      // injected at the reader boundary with a real FileSystemException and
      // asserted through the real repository path: the preparation wrap
      // keeps the 'Could not access ... to verify its current contents'
      // detail on the surfaced issue.
      final root = await Directory.systemTemp.createTemp('similar-meta-io-');
      addTearDown(() => root.delete(recursive: true));
      const accessPath = '/tmp/similar-library/source.jpg';
      final repository = _repositoryWith(
        root,
        _FakeNativeBridge(),
        <MediaEntity>[_media('source', accessPath)],
        metadataReader: _ThrowingMetadataReader(
          FileSystemException(
            'Access is denied',
            accessPath,
            const OSError('Access is denied', 13),
          ),
        ),
      );

      final result = await repository.search(
        SimilarMediaQuery(
          source: SimilarMediaSource(media: _source(accessPath)),
          mode: SimilarMediaMode.visual,
        ),
      );

      expect(result.matches, isEmpty);
      expect(result.issues, hasLength(1));
      expect(
        result.issues.single.kind,
        SimilarMediaIssueKind.sourceUnavailable,
      );
      expect(
        result.issues.single.message,
        contains('Could not access "$accessPath"'),
      );
      expect(
        result.issues.single.message,
        contains('to verify its current contents'),
      );
    },
  );

  test(
    'large-bookmark history round-trips through the off-thread encode',
    () async {
      // The size decision counts bookmark/path/name bytes against the 64KiB
      // isolate threshold (mirroring the cache-store analogue): a 70KB
      // bookmark payload forces the Isolate.run branch, and this save/load
      // round-trip exercises it through the public store behavior.
      final root = await Directory.systemTemp.createTemp(
        'similar-history-big-',
      );
      addTearDown(() => root.delete(recursive: true));
      final store = SimilarMediaHistoryStore(rootDirectory: root);
      final bookmark = 'b' * (70 * 1024);
      final snapshot = SimilarMediaHistorySnapshot(
        id: 'big-1',
        profileId: 'profile-a',
        createdAt: DateTime.utc(2026),
        query: SimilarMediaQuery(
          source: SimilarMediaSource(
            media: ImageLookupSource(
              path: '/big.mov',
              name: 'big.mov',
              size: 1,
              lastModified: DateTime.utc(2026),
              mediaType: MediaType.video,
              bookmarkData: bookmark,
            ),
          ),
          mode: SimilarMediaMode.visual,
        ),
        matches: <SimilarMediaMatch>[
          SimilarMediaMatch(
            media: MediaEntity(
              id: 'm1',
              path: '/big.mov',
              name: 'big.mov',
              type: MediaType.video,
              size: 1,
              lastModified: DateTime.utc(2026),
              tagIds: const <String>[],
              directoryId: 'd',
              bookmarkData: bookmark,
            ),
            distance: 0.1,
          ),
        ],
        issues: const <SimilarMediaIssue>[],
      );

      await store.save(snapshot);
      final reopened = SimilarMediaHistoryStore(rootDirectory: root);
      final loaded = await reopened.load('profile-a');

      expect(loaded, hasLength(1));
      expect(loaded.single.query.source.media.bookmarkData, bookmark);
      expect(loaded.single.matches.single.media.bookmarkData, bookmark);
    },
  );
}

SimilarMediaRepositoryImpl _repository(
  Directory root,
  _FakeNativeBridge native,
  List<MediaEntity> media, {
  SimilarMediaFileMetadataReader? metadataReader,
}) {
  return SimilarMediaRepositoryImpl(
    profileId: 'profile-a',
    mediaRepository: _FakeMediaRepository(media),
    directoryRepository: _FakeDirectoryRepository(<DirectoryEntity>[
      DirectoryEntity(
        id: 'library',
        path: '/tmp/similar-library',
        name: 'Library',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2026),
        bookmarkData: 'library-bookmark',
      ),
    ]),
    nativeBridge: native,
    cacheStore: SimilarMediaCacheStore(rootDirectory: root),
    historyStore: SimilarMediaHistoryStore(rootDirectory: root),
    metadataReader: metadataReader ?? _FakeMetadataReader(media),
  );
}

ImageLookupSource _source(String path, {int size = 10}) => ImageLookupSource(
  path: path,
  name: path.split('/').last,
  size: size,
  lastModified: DateTime(2026),
  mediaType: MediaType.image,
);

MediaEntity _media(String id, String path, {int size = 10}) => MediaEntity(
  id: id,
  path: path,
  name: path.split('/').last,
  type: MediaType.image,
  size: size,
  lastModified: DateTime(2026),
  tagIds: const <String>[],
  directoryId: 'library',
);

class SimilarMediaUpdateCapture {
  const SimilarMediaUpdateCapture({
    required this.path,
    required this.processed,
    required this.total,
  });

  final String? path;
  final int processed;
  final int total;
}

Future<_MediaFiles> _createMediaFiles(Directory root) async {
  final source = File('${root.path}/source.jpg');
  final candidate = File('${root.path}/candidate.jpg');
  await source.writeAsString('source bytes');
  await candidate.writeAsString('candidate bytes');
  return _MediaFiles(
    source: source,
    candidate: candidate,
    sourceStat: await source.stat(),
    candidateStat: await candidate.stat(),
  );
}

class _MediaFiles {
  const _MediaFiles({
    required this.source,
    required this.candidate,
    required this.sourceStat,
    required this.candidateStat,
  });

  final File source;
  final File candidate;
  final FileStat sourceStat;
  final FileStat candidateStat;
}

class _FakeMetadataReader implements SimilarMediaFileMetadataReader {
  _FakeMetadataReader(this.media);

  final List<MediaEntity> media;

  @override
  Future<SimilarMediaFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async {
    final match = media.where((item) => item.path == path).firstOrNull;
    if (match != null) {
      return SimilarMediaFileMetadata(
        size: match.size,
        lastModified: match.lastModified,
      );
    }
    if (path.endsWith('source.jpg')) {
      return SimilarMediaFileMetadata(size: 10, lastModified: DateTime(2026));
    }
    return null;
  }
}

class _ThrowingMetadataReader implements SimilarMediaFileMetadataReader {
  _ThrowingMetadataReader(this.error);

  final FileSystemException error;

  @override
  Future<SimilarMediaFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async {
    throw error;
  }
}

class _DelayedMetadataReader implements SimilarMediaFileMetadataReader {
  _DelayedMetadataReader({required this.size, required this.lastModified});

  final int size;
  final DateTime lastModified;
  final Completer<void> started = Completer<void>();
  final Completer<void> _release = Completer<void>();
  int activeLeases = 0;

  void release() => _release.complete();

  @override
  Future<SimilarMediaFileMetadata?> read({
    required String path,
    String? bookmarkData,
  }) async {
    activeLeases++;
    if (!started.isCompleted) {
      started.complete();
    }
    try {
      await _release.future;
      return SimilarMediaFileMetadata(size: size, lastModified: lastModified);
    } finally {
      activeLeases--;
    }
  }
}

class _FakeMediaRepository implements MediaRepository {
  _FakeMediaRepository(this.media);

  final List<MediaEntity> media;

  @override
  Future<List<MediaEntity>> getAllMedia() async => media;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _ThrowingMediaRepository implements MediaRepository {
  @override
  Future<List<MediaEntity>> getAllMedia() async {
    throw StateError('enumeration boom');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeDirectoryRepository implements DirectoryRepository {
  _FakeDirectoryRepository(this.directories);

  final List<DirectoryEntity> directories;

  @override
  Future<List<DirectoryEntity>> getDirectories() async => directories;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeNativeBridge implements SimilarMediaNativeBridge {
  final List<String> describedPaths = <String>[];
  bool failCandidate = false;
  bool failComparison = false;
  bool failSource = false;
  final Map<String, Map<String, double>> subjectByPath =
      <String, Map<String, double>>{};
  final List<double> nextDistances = <double>[];
  final Map<String, Completer<void>> describeGates =
      <String, Completer<void>>{};
  int _compareCalls = 0;

  @override
  Future<SimilarMediaDescriptor> describeMedia({
    required String requestId,
    required String path,
    required MediaType mediaType,
    String? bookmarkData,
    int? timestampMs,
  }) async {
    final gate = describeGates[path];
    if (gate != null) {
      await gate.future;
    }
    describedPaths.add(path);
    if (failSource && path.endsWith('source.jpg')) {
      throw const SimilarMediaNativeException(
        code: 'SIMILAR_MEDIA_FAILED',
        message: 'Vision failed',
        details: <String, Object>{
          'stage': 'describe',
          'nativeErrorDomain': 'Vision',
          'nativeErrorCode': 42,
          'underlyingError': 'decode failed',
        },
      );
    }
    if (failCandidate && path.endsWith('candidate.jpg')) {
      throw const SimilarMediaNativeException(
        code: 'SIMILAR_MEDIA_FAILED',
        message: 'Vision failed',
        details: <String, Object>{
          'stage': 'describe',
          'nativeErrorDomain': 'Vision',
          'nativeErrorCode': 42,
          'underlyingError': 'decode failed',
        },
      );
    }
    final subjects = subjectByPath[path];
    if (subjects != null) {
      return SimilarMediaDescriptor(
        recipe: similarMediaNativeRecipe,
        visualDescriptors: <Uint8List>[
          Uint8List.fromList(<int>[1, 2, 3]),
        ],
        subjects: subjects,
        frameTimestampsMs: <int?>[timestampMs],
        frameSubjects: <Map<String, double>>[subjects],
        timestampMs: timestampMs,
      );
    }
    return SimilarMediaDescriptor(
      recipe: similarMediaNativeRecipe,
      visualDescriptors: <Uint8List>[
        Uint8List.fromList(<int>[1, 2, 3]),
      ],
      subjects: const <String, double>{},
      frameTimestampsMs: <int?>[timestampMs],
      frameSubjects: const <Map<String, double>>[<String, double>{}],
      timestampMs: timestampMs,
    );
  }

  @override
  Future<SimilarMediaDescriptorComparison> compareVisualDescriptors({
    required String requestId,
    required List<Uint8List> sourceDescriptors,
    required List<Uint8List> candidateDescriptors,
  }) async {
    if (failComparison) {
      throw const SimilarMediaNativeException(
        code: 'SIMILAR_MEDIA_FAILED',
        message: 'Comparison failed',
        details: <String, Object>{
          'stage': 'compare',
          'nativeErrorDomain': 'Vision',
          'nativeErrorCode': 17,
        },
      );
    }
    double bestDistance = 0.25;
    if (_compareCalls < nextDistances.length) {
      bestDistance = nextDistances[_compareCalls];
    }
    _compareCalls++;
    return SimilarMediaDescriptorComparison(
      bestDistance: bestDistance,
      sourceIndex: 0,
      candidateIndex: 0,
    );
  }

  @override
  Future<void> cancel(String requestId) async {}
}

class _AlwaysFailCandidateBridge extends _FakeNativeBridge {
  @override
  Future<SimilarMediaDescriptor> describeMedia({
    required String requestId,
    required String path,
    required MediaType mediaType,
    String? bookmarkData,
    int? timestampMs,
  }) async {
    if (path.endsWith('source.jpg')) {
      return super.describeMedia(
        requestId: requestId,
        path: path,
        mediaType: mediaType,
        bookmarkData: bookmarkData,
        timestampMs: timestampMs,
      );
    }
    throw const SimilarMediaNativeException(
      code: 'SIMILAR_MEDIA_FAILED',
      message: 'Vision failed',
      details: <String, Object>{
        'stage': 'describe',
        'nativeErrorDomain': 'Vision',
        'nativeErrorCode': 42,
        'underlyingError': 'decode failed',
      },
    );
  }
}

/// Fails per-candidate description like [_AlwaysFailCandidateBridge] except
/// for one trigger path whose visual comparison throws, producing a fatal
/// operation issue after the retained backlog is already capped.
class _FatalAfterCapBridge extends _FakeNativeBridge {
  _FatalAfterCapBridge(this.triggerPath) {
    failComparison = true;
  }

  final String triggerPath;

  @override
  Future<SimilarMediaDescriptor> describeMedia({
    required String requestId,
    required String path,
    required MediaType mediaType,
    String? bookmarkData,
    int? timestampMs,
  }) async {
    if (path == triggerPath || path.endsWith('source.jpg')) {
      return super.describeMedia(
        requestId: requestId,
        path: path,
        mediaType: mediaType,
        bookmarkData: bookmarkData,
        timestampMs: timestampMs,
      );
    }
    throw const SimilarMediaNativeException(
      code: 'SIMILAR_MEDIA_FAILED',
      message: 'Vision failed',
      details: <String, Object>{
        'stage': 'describe',
        'nativeErrorDomain': 'Vision',
        'nativeErrorCode': 42,
        'underlyingError': 'decode failed',
      },
    );
  }
}

SimilarMediaRepositoryImpl _repositoryWith(
  Directory root,
  _FakeNativeBridge native,
  List<MediaEntity> media, {
  SimilarMediaFileMetadataReader? metadataReader,
  Uuid? uuid,
}) {
  return SimilarMediaRepositoryImpl(
    profileId: 'profile-a',
    mediaRepository: _FakeMediaRepository(media),
    directoryRepository: _FakeDirectoryRepository(<DirectoryEntity>[
      DirectoryEntity(
        id: 'library',
        path: '/tmp/similar-library',
        name: 'Library',
        thumbnailPath: null,
        tagIds: const <String>[],
        lastModified: DateTime(2026),
        bookmarkData: 'library-bookmark',
      ),
    ]),
    nativeBridge: native,
    cacheStore: SimilarMediaCacheStore(rootDirectory: root),
    historyStore: SimilarMediaHistoryStore(rootDirectory: root),
    metadataReader: metadataReader ?? _FakeMetadataReader(media),
    uuid: uuid ?? const Uuid(),
  );
}

void _expectEquivalentTerminals(
  SimilarMediaSearchResult withUpdates,
  SimilarMediaSearchResult withoutUpdates,
) {
  expect(withoutUpdates.matches.length, withUpdates.matches.length);
  for (var i = 0; i < withUpdates.matches.length; i++) {
    final a = withUpdates.matches[i];
    final b = withoutUpdates.matches[i];
    expect(b.media.id, a.media.id);
    expect(b.media.path, a.media.path);
    expect(b.media.size, a.media.size);
    expect(b.media.bookmarkData, a.media.bookmarkData);
    expect(b.distance, a.distance);
  }
  expect(
    withoutUpdates.issues
        .map((issue) => '${issue.kind}:${issue.mediaId}:${issue.message}')
        .toList(),
    withUpdates.issues
        .map((issue) => '${issue.kind}:${issue.mediaId}:${issue.message}')
        .toList(),
  );
  expect(withoutUpdates.progress.processed, withUpdates.progress.processed);
  expect(withoutUpdates.progress.total, withUpdates.progress.total);
  expect(withoutUpdates.progress.isComplete, withUpdates.progress.isComplete);
  expect(withoutUpdates.progress.isCancelled, withUpdates.progress.isCancelled);
  expect(
    withoutUpdates.progress.currentMediaPath,
    withUpdates.progress.currentMediaPath,
  );
  expect(withoutUpdates.hasOperationError, withUpdates.hasOperationError);
}

class _CountingUuid extends Uuid {
  _CountingUuid();

  int v4Calls = 0;
  int _next = 0;

  @override
  String v4({Map<String, dynamic>? options, Object? config}) {
    v4Calls++;
    _next++;
    return 'test-prefix-$_next';
  }
}

class _CountingCancellation extends DuplicateScanCancellation {
  int addListenerCalls = 0;
  int activeListenerCount = 0;
  int maxActiveListenerCount = 0;

  @override
  void Function() addListener(void Function() listener) {
    addListenerCalls++;
    activeListenerCount++;
    if (activeListenerCount > maxActiveListenerCount) {
      maxActiveListenerCount = activeListenerCount;
    }
    final remove = super.addListener(listener);
    return () {
      activeListenerCount--;
      remove();
    };
  }
}

class _RecordingCompareBridge extends _FakeNativeBridge {
  final List<String> compareRequestIds = <String>[];
  final List<String> cancelRequestIds = <String>[];
  Future<void>? compareGate;

  @override
  Future<SimilarMediaDescriptorComparison> compareVisualDescriptors({
    required String requestId,
    required List<Uint8List> sourceDescriptors,
    required List<Uint8List> candidateDescriptors,
  }) async {
    compareRequestIds.add(requestId);
    final gate = compareGate;
    if (gate != null) {
      await gate;
    }
    return super.compareVisualDescriptors(
      requestId: requestId,
      sourceDescriptors: sourceDescriptors,
      candidateDescriptors: candidateDescriptors,
    );
  }

  @override
  Future<void> cancel(String requestId) async {
    cancelRequestIds.add(requestId);
  }
}

class _CountingMedia extends MediaEntity {
  _CountingMedia({required super.id, required super.path})
    : super(
        name: path.split('/').last,
        type: MediaType.image,
        size: 10,
        lastModified: DateTime(2026),
        tagIds: const <String>[],
        directoryId: 'library',
      );

  int copyCount = 0;

  @override
  MediaEntity copyWith({
    String? id,
    String? path,
    String? name,
    MediaType? type,
    int? size,
    DateTime? lastModified,
    List<String>? tagIds,
    String? directoryId,
    String? bookmarkData,
  }) {
    copyCount++;
    return super.copyWith(
      id: id,
      path: path,
      name: name,
      type: type,
      size: size,
      lastModified: lastModified,
      tagIds: tagIds,
      directoryId: directoryId,
      bookmarkData: bookmarkData,
    );
  }
}
