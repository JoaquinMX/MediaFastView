import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/core/models/media_lookup_mode.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/dismissed_group_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/perceptual_hash_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/data_sources/video_frame_hash_data_source.dart';
import 'package:media_fast_view/features/duplicates/data/repositories/duplicate_repository_impl.dart';
import 'package:media_fast_view/features/duplicates/data/services/perceptual_hasher.dart';
import 'package:media_fast_view/features/duplicates/data/services/video_thumbnail_hasher.dart';
import 'package:media_fast_view/features/duplicates/data/services/video_frame_hasher.dart';
import 'package:media_fast_view/features/duplicates/data/services/preparation_failure_store.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_scan_progress.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/duplicate_sensitivity.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/keeper_strategy.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_source.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_verification_summary.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/image_lookup_query.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/perceptual_hash.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_frame_hash.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/video_preparation_failure.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';
import 'package:media_fast_view/features/media_library/domain/repositories/media_repository.dart';

import '../duplicate_test_helpers.dart';

class _FakeMediaRepository implements MediaRepository {
  _FakeMediaRepository(this.media);

  final List<MediaEntity> media;

  @override
  Future<List<MediaEntity>> getAllMedia() async => media;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeHashDataSource implements PerceptualHashDataSource {
  _FakeHashDataSource(this.store);

  final Map<String, PerceptualHash> store;
  final List<List<PerceptualHash>> writes = [];

  @override
  Future<Map<String, PerceptualHash>> getByMediaIds(
    Iterable<String> mediaIds,
  ) async {
    return {
      for (final id in mediaIds)
        if (store.containsKey(id)) id: store[id]!,
    };
  }

  @override
  Future<void> putAll(List<PerceptualHash> hashes) async {
    writes.add(hashes);
    store.addAll({for (final hash in hashes) hash.mediaId: hash});
  }
}

class _BlockingRejectingHashDataSource extends _FakeHashDataSource {
  _BlockingRejectingHashDataSource(super.store);

  final Completer<void> writeStarted = Completer<void>();
  final Completer<void> rejectWrite = Completer<void>();

  @override
  Future<void> putAll(List<PerceptualHash> hashes) async {
    if (!writeStarted.isCompleted) {
      writeStarted.complete();
    }
    await rejectWrite.future;
    throw StateError('database write failed');
  }
}

class _BlockingSuccessfulHashDataSource extends _FakeHashDataSource {
  _BlockingSuccessfulHashDataSource(super.store);

  final Completer<void> writeStarted = Completer<void>();
  final Completer<void> completeWrite = Completer<void>();

  @override
  Future<void> putAll(List<PerceptualHash> hashes) async {
    if (!writeStarted.isCompleted) {
      writeStarted.complete();
    }
    await completeWrite.future;
    await super.putAll(hashes);
  }
}

class _FakeDismissedDataSource implements DismissedGroupDataSource {
  final Set<String> signatures = {};

  @override
  Future<Set<String>> getSignatures() async => signatures;

  @override
  Future<void> add(String signature) async => signatures.add(signature);
}

class _FakeHasher extends PerceptualHasher {
  _FakeHasher(this.results);

  final Map<String, ImageHashResult?> results;
  final List<String> hashedPaths = <String>[];

  @override
  Future<ImageHashResult?> hashFile(String path) async {
    hashedPaths.add(path);
    return results[path];
  }
}

class _GatedHasher extends PerceptualHasher {
  _GatedHasher(this.results, this.gates, this.started);

  final Map<String, ImageHashResult?> results;
  final Map<String, Completer<void>> gates;
  final Map<String, Completer<void>> started;

  @override
  Future<ImageHashResult?> hashFile(String path) async {
    started[path]?.complete();
    final gate = gates[path];
    if (gate != null) {
      await gate.future;
    }
    return results[path];
  }
}

class _ThrowingImageHasher extends PerceptualHasher {
  _ThrowingImageHasher(this.results, this.throwFor);

  final Map<String, ImageHashResult?> results;
  final Set<String> throwFor;
  final List<String> hashedPaths = <String>[];

  @override
  Future<ImageHashResult?> hashFile(String path) async {
    hashedPaths.add(path);
    if (throwFor.contains(path)) {
      throw StateError('undecodable image');
    }
    return results[path];
  }
}

class _FakeVideoThumbnailHasher implements VideoThumbnailHasher {
  _FakeVideoThumbnailHasher(this.results);

  final Map<String, ImageHashResult?> results;
  final List<String> hashedPaths = <String>[];

  @override
  Future<ImageHashResult?> hashVideo({
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
  }) async {
    hashedPaths.add(path);
    return results[path];
  }
}

class _FakeVideoFrameHashDataSource implements VideoFrameHashDataSource {
  _FakeVideoFrameHashDataSource(this.store);

  final Map<String, List<VideoFrameHash>> store;
  final List<Map<String, List<VideoFrameHash>>> writes =
      <Map<String, List<VideoFrameHash>>>[];

  @override
  Future<Map<String, List<VideoFrameHash>>> getByMediaIds(
    Iterable<String> mediaIds,
  ) async {
    return <String, List<VideoFrameHash>>{
      for (final mediaId in mediaIds)
        if (store[mediaId] case final hashes?) mediaId: hashes,
    };
  }

  @override
  Future<void> replaceAll(
    Map<String, List<VideoFrameHash>> hashesByMediaId,
  ) async {
    writes.add(hashesByMediaId);
    store.addAll(hashesByMediaId);
  }
}

class _BlockingRejectingVideoFrameHashDataSource
    extends _FakeVideoFrameHashDataSource {
  _BlockingRejectingVideoFrameHashDataSource(super.store);

  final Completer<void> writeStarted = Completer<void>();
  final Completer<void> rejectWrite = Completer<void>();

  @override
  Future<void> replaceAll(
    Map<String, List<VideoFrameHash>> hashesByMediaId,
  ) async {
    if (!writeStarted.isCompleted) {
      writeStarted.complete();
    }
    await rejectWrite.future;
    throw StateError('database write failed');
  }
}

class _BlockingSuccessfulVideoFrameHashDataSource
    extends _FakeVideoFrameHashDataSource {
  _BlockingSuccessfulVideoFrameHashDataSource(super.store);

  final Completer<void> writeStarted = Completer<void>();
  final Completer<void> completeWrite = Completer<void>();

  @override
  Future<void> replaceAll(
    Map<String, List<VideoFrameHash>> hashesByMediaId,
  ) async {
    if (!writeStarted.isCompleted) {
      writeStarted.complete();
    }
    await completeWrite.future;
    await super.replaceAll(hashesByMediaId);
  }
}

class _FakeVideoFrameHasher implements VideoFrameHasher {
  _FakeVideoFrameHasher(this.results);

  final Map<String, List<VideoFrameHash>?> results;
  final List<String> hashedPaths = <String>[];

  @override
  Future<List<VideoFrameHash>?> hashVideo({
    required String mediaId,
    required String path,
    required int size,
    required DateTime lastModified,
    String? bookmarkData,
    DuplicateScanCancellation? cancellation,
  }) async {
    hashedPaths.add(path);
    return results[path];
  }
}

PerceptualHash hashFor(
  MediaEntity media,
  int hash, {
  int width = 100,
  int height = 100,
}) {
  return PerceptualHash(
    mediaId: media.id,
    hash: hash,
    width: width,
    height: height,
    fingerprint: visualPerceptualFingerprint(
      mediaType: media.type,
      size: media.size,
      lastModified: media.lastModified,
    ),
  );
}

List<VideoFrameHash> frameHashesFor(
  MediaEntity video,
  List<int> hashes, {
  String? fingerprint,
}) {
  return <VideoFrameHash>[
    for (var index = 0; index < videoFrameSamplePercents.length; index++)
      VideoFrameHash(
        mediaId: video.id,
        positionPercent: videoFrameSamplePercents[index],
        timestamp: Duration(seconds: (index + 1) * 10),
        hash: hashes[index],
        width: 512,
        height: 288,
        fingerprint:
            fingerprint ??
            videoFrameLookupFingerprint(
              size: video.size,
              lastModified: video.lastModified,
            ),
      ),
  ];
}

void main() {
  group('DuplicateRepositoryImpl.loadGroups', () {
    test('clusters hashed images and picks the keeper by strategy', () async {
      final m1 = buildMedia('m1', size: 9000);
      final m2 = buildMedia('m2', size: 2000);
      final m3 = buildMedia('m3', size: 3000);
      final m4 = buildMedia('m4', size: 1000); // no cached hash

      final hashDataSource = _FakeHashDataSource({
        'm1': hashFor(m1, 0, width: 4000, height: 3000),
        'm2': hashFor(m2, 3, width: 1000, height: 750), // 2 bits from m1
        'm3': hashFor(m3, 0xFFFF, width: 500, height: 500), // far
      });

      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository([m1, m2, m3, m4]),
        hashDataSource: hashDataSource,
        dismissedDataSource: _FakeDismissedDataSource(),
      );

      final groups = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.balanced,
        keeperStrategy: KeeperStrategy.highestResolution,
      );

      expect(groups, hasLength(1));
      final group = groups.single;
      expect(group.candidates.map((c) => c.id).toSet(), {'m1', 'm2'});
      expect(group.keeperId, 'm1'); // highest resolution
      expect(group.removable.map((c) => c.id), ['m2']);
      expect(group.reclaimableBytes, 2000);
    });

    test('excludes dismissed groups', () async {
      final m1 = buildMedia('m1');
      final m2 = buildMedia('m2');
      final dismissed = _FakeDismissedDataSource()..signatures.add('m1|m2');

      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository([m1, m2]),
        hashDataSource: _FakeHashDataSource({
          'm1': hashFor(m1, 0),
          'm2': hashFor(m2, 0),
        }),
        dismissedDataSource: dismissed,
      );

      final groups = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.balanced,
        keeperStrategy: KeeperStrategy.highestResolution,
      );

      expect(groups, isEmpty);
    });

    test('excludes hashes whose source fingerprint is stale', () async {
      final current = buildMedia('current');
      final stale = buildMedia('stale');
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository([current, stale]),
        hashDataSource: _FakeHashDataSource({
          'current': hashFor(current, 0),
          'stale': hashFor(stale, 0).copyWith(fingerprint: 'old-source'),
        }),
        dismissedDataSource: _FakeDismissedDataSource(),
      );

      final groups = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.strict,
        keeperStrategy: KeeperStrategy.highestResolution,
      );

      expect(groups, isEmpty);
    });

    test('sorts groups by reclaimable bytes, largest first', () async {
      // Group A: two 500-byte copies -> reclaim 500. Group B: two 9000 -> 9000.
      final a1 = buildMedia('a1', size: 500);
      final a2 = buildMedia('a2', size: 500);
      final b1 = buildMedia('b1', size: 9000);
      final b2 = buildMedia('b2', size: 9000);

      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository([a1, a2, b1, b2]),
        hashDataSource: _FakeHashDataSource({
          'a1': hashFor(a1, 0),
          'a2': hashFor(a2, 0),
          'b1': hashFor(b1, 0xFFFF),
          'b2': hashFor(b2, 0xFFFF),
        }),
        dismissedDataSource: _FakeDismissedDataSource(),
      );

      final groups = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.strict,
        keeperStrategy: KeeperStrategy.largestFile,
      );

      expect(groups, hasLength(2));
      expect(groups.first.reclaimableBytes, 9000);
      expect(groups.last.reclaimableBytes, 500);
    });

    test('clusters large candidate sets away from the event loop', () async {
      final media = List<MediaEntity>.generate(
        20000,
        (index) => buildMedia('large-$index'),
      );
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(media),
        hashDataSource: _FakeHashDataSource({
          for (final item in media) item.id: hashFor(item, 0),
        }),
        dismissedDataSource: _FakeDismissedDataSource(),
      );
      var heartbeat = 0;
      final timer = Timer.periodic(Duration.zero, (_) => heartbeat++);
      addTearDown(timer.cancel);

      final groups = await repository.loadGroups(
        sensitivity: DuplicateSensitivity.strict,
        keeperStrategy: KeeperStrategy.largestFile,
      );
      timer.cancel();

      expect(groups, hasLength(1));
      expect(groups.single.copyCount, media.length);
      expect(heartbeat, greaterThan(0));
    });
  });

  group('DuplicateRepositoryImpl.hashLibrary', () {
    test('reuses cached hashes without decoding or writing', () async {
      final m1 = buildMedia('m1');
      final m2 = buildMedia('m2');
      final hashDataSource = _FakeHashDataSource({
        'm1': hashFor(m1, 0),
        'm2': hashFor(m2, 0),
      });

      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository([m1, m2]),
        hashDataSource: hashDataSource,
        dismissedDataSource: _FakeDismissedDataSource(),
      );

      final events = await repository.hashLibrary().toList();

      final last = events.last;
      expect(last.isComplete, isTrue);
      expect(last.processed, 2);
      expect(last.reused, 2);
      expect(last.failed, 0);
      expect(hashDataSource.writes, isEmpty);
    });

    test(
      'image fast path banks successes and counts a throwing decode',
      () async {
        final first = buildMedia('fast-first');
        final corrupt = buildMedia('fast-corrupt');
        final last = buildMedia('fast-last');
        final hasher = _ThrowingImageHasher(
          <String, ImageHashResult?>{
            first.path: const ImageHashResult(hash: 1, width: 64, height: 64),
            last.path: const ImageHashResult(hash: 2, width: 64, height: 64),
          },
          <String>{corrupt.path},
        );
        final store = _FakeHashDataSource(<String, PerceptualHash>{});
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository([first, corrupt, last]),
          hashDataSource: store,
          dismissedDataSource: _FakeDismissedDataSource(),
          hasher: hasher,
        );

        final events = await repository.hashLibrary().toList();

        expect(events.last.isComplete, isTrue);
        expect(events.last.processed, 3);
        expect(events.last.failed, 1);
        // Sequential decode in input order, shared persistence: the two
        // successes land, the throwing file counts as failed.
        expect(hasher.hashedPaths, <String>[
          first.path,
          corrupt.path,
          last.path,
        ]);
        expect(store.store.keys, containsAll([first.id, last.id]));
        expect(store.store.keys, isNot(contains(corrupt.id)));
      },
    );

    test(
      'incremental scan emits each persisted item before completion',
      () async {
        final m1 = buildMedia('m1');
        final m2 = buildMedia('m2');
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository([m1, m2]),
          hashDataSource: _FakeHashDataSource({
            'm1': hashFor(m1, 0),
            'm2': hashFor(m2, 0),
          }),
          dismissedDataSource: _FakeDismissedDataSource(),
        );

        final events = await repository.hashLibraryIncremental().toList();

        expect(events.any((event) => event.processed == 1), isTrue);
        expect(events.last.isComplete, isTrue);
        expect(events.last.processed, 2);
      },
    );

    test(
      'incremental scan publishes groups before a later image resolves',
      () async {
        final first = buildMedia('first');
        final second = buildMedia('second');
        final third = buildMedia('third');
        final thirdGate = Completer<void>();
        final thirdStarted = Completer<void>();
        final hashDataSource = _FakeHashDataSource({});
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository([first, second, third]),
          hashDataSource: hashDataSource,
          dismissedDataSource: _FakeDismissedDataSource(),
          hasher: _GatedHasher(
            {
              first.path: const ImageHashResult(
                hash: 0,
                width: 100,
                height: 100,
              ),
              second.path: const ImageHashResult(
                hash: 0,
                width: 100,
                height: 100,
              ),
              third.path: const ImageHashResult(
                hash: 0xFFFF,
                width: 100,
                height: 100,
              ),
            },
            {third.path: thirdGate},
            {third.path: thirdStarted},
          ),
        );
        final done = Completer<void>();
        final subscription = repository.hashLibraryIncremental().listen(
          (_) {},
          onError: done.completeError,
          onDone: done.complete,
        );

        await thirdStarted.future;
        expect(hashDataSource.store.keys, containsAll([first.id, second.id]));
        final groups = await repository.loadGroups(
          sensitivity: DuplicateSensitivity.strict,
          keeperStrategy: KeeperStrategy.highestResolution,
        );
        expect(groups, hasLength(1));
        expect(
          groups.single.candidates.map((candidate) => candidate.id),
          containsAll([first.id, second.id]),
        );
        expect(
          groups.single.candidates.map((candidate) => candidate.id),
          isNot(contains(third.id)),
        );

        thirdGate.complete();
        await done.future;
        await subscription.cancel();
      },
    );

    test('emits a single complete event for an empty library', () async {
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(const []),
        hashDataSource: _FakeHashDataSource({}),
        dismissedDataSource: _FakeDismissedDataSource(),
      );

      final events = await repository.hashLibrary().toList();

      expect(events, hasLength(1));
      expect(events.single.total, 0);
      expect(events.single.isComplete, isTrue);
    });

    test('stops early when cancelled', () async {
      final media = List.generate(50, (i) => buildMedia('m$i'));
      final cache = {for (final m in media) m.id: hashFor(m, 0)};
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(media),
        hashDataSource: _FakeHashDataSource(cache),
        dismissedDataSource: _FakeDismissedDataSource(),
      );

      final cancellation = DuplicateScanCancellation()..cancel();
      final events = await repository
          .hashLibrary(cancellation: cancellation)
          .toList();

      expect(events.last.isCancelled, isTrue);
      expect(events.last.processed, lessThan(50));
    });

    test(
      'reports cancellation when a media batch write rejects after cancellation',
      () async {
        final media = List.generate(
          64,
          (index) => buildMedia('batch-video-$index', type: MediaType.video),
        );
        final dataSource = _BlockingRejectingHashDataSource({});
        final videoHasher = _FakeVideoThumbnailHasher({
          for (final video in media)
            video.path: const ImageHashResult(hash: 0, width: 512, height: 288),
        });
        final root = await Directory.systemTemp.createTemp(
          'cancelled-media-batch-',
        );
        addTearDown(() async {
          if (await root.exists()) {
            await root.delete(recursive: true);
          }
        });
        final failureStore = PreparationFailureStore(rootDirectory: root);
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(media),
          hashDataSource: dataSource,
          dismissedDataSource: _FakeDismissedDataSource(),
          videoThumbnailHasher: videoHasher,
          preparationFailureStore: failureStore,
        );
        final cancellation = DuplicateScanCancellation();
        final events = <DuplicateScanProgress>[];
        final done = Completer<void>();
        final subscription = repository
            .hashLibrary(
              cancellation: cancellation,
              mediaTypes: const <MediaType>{MediaType.video},
              trackVideoPreparation: true,
            )
            .listen(
              events.add,
              onError: (Object error, StackTrace stackTrace) {
                if (!done.isCompleted) {
                  done.completeError(error, stackTrace);
                }
              },
              onDone: () {
                if (!done.isCompleted) {
                  done.complete();
                }
              },
            );

        await dataSource.writeStarted.future;
        expect(events.last.stage, VideoPreparationStage.chunkPersistence);
        expect(events.last.currentVideoId, media.last.id);
        expect(events.last.currentVideoPath, media.last.path);
        expect(events.last.isComplete, isFalse);

        cancellation.cancel();
        dataSource.rejectWrite.complete();
        await done.future;
        await subscription.cancel();

        expect(events.last.isCancelled, isTrue);
        expect(events.last.outcome, isA<VideoPreparationCancelled>());
        expect(await failureStore.getFailures(profileId: 'default'), isEmpty);
      },
    );

    test(
      'reports cancellation when a media final write rejects after cancellation',
      () async {
        final video = buildMedia('final-video', type: MediaType.video);
        final dataSource = _BlockingRejectingHashDataSource({});
        final videoHasher = _FakeVideoThumbnailHasher({
          video.path: const ImageHashResult(hash: 0, width: 512, height: 288),
        });
        final root = await Directory.systemTemp.createTemp(
          'cancelled-media-final-',
        );
        addTearDown(() async {
          if (await root.exists()) {
            await root.delete(recursive: true);
          }
        });
        final failureStore = PreparationFailureStore(rootDirectory: root);
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[video]),
          hashDataSource: dataSource,
          dismissedDataSource: _FakeDismissedDataSource(),
          videoThumbnailHasher: videoHasher,
          preparationFailureStore: failureStore,
        );
        final cancellation = DuplicateScanCancellation();
        final events = <DuplicateScanProgress>[];
        final done = Completer<void>();
        final subscription = repository
            .hashLibrary(
              cancellation: cancellation,
              mediaTypes: const <MediaType>{MediaType.video},
              trackVideoPreparation: true,
            )
            .listen(
              events.add,
              onError: (Object error, StackTrace stackTrace) {
                if (!done.isCompleted) {
                  done.completeError(error, stackTrace);
                }
              },
              onDone: () {
                if (!done.isCompleted) {
                  done.complete();
                }
              },
            );

        await dataSource.writeStarted.future;
        expect(events.last.stage, VideoPreparationStage.chunkPersistence);
        expect(events.last.currentVideoId, video.id);
        expect(events.last.currentVideoPath, video.path);
        expect(events.last.isComplete, isFalse);

        cancellation.cancel();
        dataSource.rejectWrite.complete();
        await done.future;
        await subscription.cancel();

        expect(events.last.isCancelled, isTrue);
        expect(events.last.outcome, isA<VideoPreparationCancelled>());
        expect(await failureStore.getFailures(profileId: 'default'), isEmpty);
      },
    );

    test(
      'does not complete after a successful media batch write is cancelled',
      () async {
        final media = List.generate(
          64,
          (index) => buildMedia(
            'successful-batch-video-$index',
            type: MediaType.video,
          ),
        );
        final dataSource = _BlockingSuccessfulHashDataSource({});
        final videoHasher = _FakeVideoThumbnailHasher({
          for (final video in media)
            video.path: const ImageHashResult(hash: 0, width: 512, height: 288),
        });
        final root = await Directory.systemTemp.createTemp(
          'cancelled-successful-media-batch-',
        );
        addTearDown(() async {
          if (await root.exists()) {
            await root.delete(recursive: true);
          }
        });
        final failureStore = PreparationFailureStore(rootDirectory: root);
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(media),
          hashDataSource: dataSource,
          dismissedDataSource: _FakeDismissedDataSource(),
          videoThumbnailHasher: videoHasher,
          preparationFailureStore: failureStore,
        );
        final cancellation = DuplicateScanCancellation();
        final events = <DuplicateScanProgress>[];
        final done = Completer<void>();
        final subscription = repository
            .hashLibrary(
              cancellation: cancellation,
              mediaTypes: const <MediaType>{MediaType.video},
              trackVideoPreparation: true,
            )
            .listen(
              events.add,
              onError: (Object error, StackTrace stackTrace) {
                if (!done.isCompleted) {
                  done.completeError(error, stackTrace);
                }
              },
              onDone: () {
                if (!done.isCompleted) {
                  done.complete();
                }
              },
            );

        await dataSource.writeStarted.future;
        expect(events.last.stage, VideoPreparationStage.chunkPersistence);
        expect(events.last.currentVideoId, media.last.id);
        expect(events.last.isComplete, isFalse);

        cancellation.cancel();
        dataSource.completeWrite.complete();
        await done.future;
        await subscription.cancel();

        expect(events.last.isCancelled, isTrue);
        expect(events.last.isComplete, isFalse);
        expect(events.where((event) => event.isComplete), isEmpty);
        expect(await failureStore.getFailures(profileId: 'default'), isEmpty);
      },
    );
  });

  group('DuplicateRepositoryImpl image lookup', () {
    test(
      'suppresses an unchanged failure after restart until explicit retry',
      () async {
        final video = buildMedia('failed-video', type: MediaType.video);
        final root = await Directory.systemTemp.createTemp(
          'duplicate-diagnostics-',
        );
        addTearDown(() async {
          if (await root.exists()) {
            await root.delete(recursive: true);
          }
        });
        final hashes = _FakeHashDataSource(<String, PerceptualHash>{});
        final videoHasher = _FakeVideoThumbnailHasher(
          <String, ImageHashResult?>{video.path: null},
        );

        final firstRepository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[video]),
          hashDataSource: hashes,
          dismissedDataSource: _FakeDismissedDataSource(),
          videoThumbnailHasher: videoHasher,
          preparationFailureStore: PreparationFailureStore(rootDirectory: root),
          profileId: 'profile',
        );
        final first = await firstRepository
            .hashLibrary(
              mediaTypes: const <MediaType>{MediaType.video},
              trackVideoPreparation: true,
            )
            .toList();
        expect(first.last.newFailureCount, 1);
        expect(videoHasher.hashedPaths, <String>[video.path]);

        final restartedRepository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[video]),
          hashDataSource: hashes,
          dismissedDataSource: _FakeDismissedDataSource(),
          videoThumbnailHasher: videoHasher,
          preparationFailureStore: PreparationFailureStore(rootDirectory: root),
          profileId: 'profile',
        );
        final suppressed = await restartedRepository
            .hashLibrary(
              mediaTypes: const <MediaType>{MediaType.video},
              trackVideoPreparation: true,
            )
            .toList();
        expect(suppressed.last.excludedFailureCount, 1);
        expect(videoHasher.hashedPaths, <String>[video.path]);

        videoHasher.results[video.path] = const ImageHashResult(
          hash: 0,
          width: 512,
          height: 288,
        );
        final retried = await restartedRepository
            .hashLibrary(
              mediaTypes: const <MediaType>{MediaType.video},
              retryFailed: true,
              trackVideoPreparation: true,
            )
            .toList();
        expect(retried.last.failed, 0);
        expect(videoHasher.hashedPaths, <String>[video.path, video.path]);
        expect(
          await PreparationFailureStore(
            rootDirectory: root,
          ).getFailures(profileId: 'profile'),
          isEmpty,
        );
      },
    );

    test('reports current cache coverage and excludes stale hashes', () async {
      final current = buildMedia('current');
      final stale = buildMedia('stale');
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(<MediaEntity>[current, stale]),
        hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{
          current.id: hashFor(current, 0),
          stale.id: hashFor(stale, 0).copyWith(fingerprint: 'stale'),
        }),
        dismissedDataSource: _FakeDismissedDataSource(),
      );

      final coverage = await repository.getLibraryCoverage();

      expect(coverage.totalImages, 2);
      expect(coverage.readyImages, 1);
      expect(coverage.pendingImages, 1);
    });

    test(
      'matches multiple queries closest-first and includes exact matches',
      () async {
        final exact = buildMedia('exact');
        final close = buildMedia('close');
        final far = buildMedia('far');
        final hasher = _FakeHasher(<String, ImageHashResult?>{
          '/query-a.jpg': const ImageHashResult(
            hash: 0,
            width: 800,
            height: 600,
          ),
          '/query-b.jpg': const ImageHashResult(
            hash: 0xFFFF,
            width: 900,
            height: 700,
          ),
        });
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[
            exact,
            close,
            far,
          ]),
          hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{
            exact.id: hashFor(exact, 0),
            close.id: hashFor(close, 3),
            far.id: hashFor(far, 0xFFFF),
          }),
          dismissedDataSource: _FakeDismissedDataSource()
            ..signatures.add('${exact.id}|${close.id}'),
          hasher: hasher,
        );
        final sources = <ImageLookupSource>[
          ImageLookupSource(
            path: '/query-a.jpg',
            name: 'query-a.jpg',
            size: 100,
            lastModified: DateTime(2024),
          ),
          ImageLookupSource(
            path: '/query-b.jpg',
            name: 'query-b.jpg',
            size: 200,
            lastModified: DateTime(2024),
          ),
        ];

        final batch = await repository.findImageMatches(
          sources: sources,
          sensitivity: DuplicateSensitivity.strict,
        );

        expect(batch.results, hasLength(2));
        expect(
          batch.results.first.matches.map((match) => match.candidate.id),
          <String>[exact.id, close.id],
        );
        expect(
          batch.results.first.matches.map((match) => match.distance),
          <int>[0, 2],
        );
        expect(batch.results.last.matches.single.candidate.id, far.id);
        expect(hasher.hashedPaths, <String>['/query-a.jpg', '/query-b.jpg']);
      },
    );

    test('rematches existing queries without hashing them again', () async {
      final close = buildMedia('close');
      final hasher = _FakeHasher(<String, ImageHashResult?>{
        '/query.jpg': const ImageHashResult(hash: 0, width: 800, height: 600),
      });
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(<MediaEntity>[close]),
        hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{
          close.id: hashFor(close, 0xFF),
        }),
        dismissedDataSource: _FakeDismissedDataSource(),
        hasher: hasher,
      );
      final source = ImageLookupSource(
        path: '/query.jpg',
        name: 'query.jpg',
        size: 100,
        lastModified: DateTime(2024),
      );
      final strict = await repository.findImageMatches(
        sources: <ImageLookupSource>[source],
        sensitivity: DuplicateSensitivity.strict,
      );

      final loose = await repository.rematchImageQueries(
        queries: <ImageLookupQuery>[strict.results.single.query!],
        sensitivity: DuplicateSensitivity.loose,
      );

      expect(strict.results.single.matches, isEmpty);
      expect(loose.results.single.matches.single.candidate.id, close.id);
      expect(hasher.hashedPaths, <String>['/query.jpg']);
    });

    test('matches video miniatures only against indexed videos', () async {
      final exactVideo = buildMedia('video-exact', type: MediaType.video);
      final closeVideo = buildMedia('video-close', type: MediaType.video);
      final identicalImage = buildMedia('image-exact');
      final videoHasher = _FakeVideoThumbnailHasher(<String, ImageHashResult?>{
        '/query.mov': const ImageHashResult(hash: 0, width: 512, height: 288),
      });
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(<MediaEntity>[
          exactVideo,
          closeVideo,
          identicalImage,
        ]),
        hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{
          exactVideo.id: hashFor(exactVideo, 0),
          closeVideo.id: hashFor(closeVideo, 3),
          identicalImage.id: hashFor(identicalImage, 0),
        }),
        dismissedDataSource: _FakeDismissedDataSource(),
        videoThumbnailHasher: videoHasher,
      );
      final source = ImageLookupSource(
        path: '/query.mov',
        name: 'query.mov',
        size: 5000,
        lastModified: DateTime(2024),
        mediaType: MediaType.video,
      );

      final batch = await repository.findImageMatches(
        sources: <ImageLookupSource>[source],
        sensitivity: DuplicateSensitivity.strict,
      );

      expect(
        batch.results.single.matches.map((match) => match.candidate.id),
        <String>[exactVideo.id, closeVideo.id],
      );
      expect(batch.searchedLibraryImages, 2);
      expect(videoHasher.hashedPaths, <String>['/query.mov']);
    });

    test('prepares only requested video miniature hashes', () async {
      final image = buildMedia('image');
      final video = buildMedia('video', type: MediaType.video);
      final imageHasher = _FakeHasher(<String, ImageHashResult?>{});
      final videoHasher = _FakeVideoThumbnailHasher(<String, ImageHashResult?>{
        video.path: const ImageHashResult(hash: 42, width: 512, height: 288),
      });
      final hashes = _FakeHashDataSource(<String, PerceptualHash>{});
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(<MediaEntity>[image, video]),
        hashDataSource: hashes,
        dismissedDataSource: _FakeDismissedDataSource(),
        hasher: imageHasher,
        videoThumbnailHasher: videoHasher,
      );

      final events = await repository
          .hashLibrary(mediaTypes: const <MediaType>{MediaType.video})
          .toList();

      expect(events.last.total, 1);
      expect(events.last.isComplete, isTrue);
      expect(imageHasher.hashedPaths, isEmpty);
      expect(videoHasher.hashedPaths, <String>[video.path]);
      expect(hashes.store[video.id]?.hash, 42);
      expect(
        hashes.store[video.id]?.fingerprint,
        startsWith('video_thumbnail_v1_'),
      );
    });

    test(
      'continues after one video preparation fails and searches current indexes',
      () async {
        final failed = buildMedia('failed-video', type: MediaType.video);
        final ready = buildMedia('ready-video', type: MediaType.video);
        final staleHash = hashFor(failed, 0).copyWith(fingerprint: 'stale');
        final hashes = _FakeHashDataSource(<String, PerceptualHash>{
          failed.id: staleHash,
        });
        final videoHasher = _FakeVideoThumbnailHasher(<
          String,
          ImageHashResult?
        >{
          failed.path: null,
          ready.path: const ImageHashResult(hash: 0, width: 512, height: 288),
          '/query.mov': const ImageHashResult(hash: 0, width: 512, height: 288),
        });
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[failed, ready]),
          hashDataSource: hashes,
          dismissedDataSource: _FakeDismissedDataSource(),
          videoThumbnailHasher: videoHasher,
        );

        final preparation = await repository
            .hashLibrary(mediaTypes: const <MediaType>{MediaType.video})
            .toList();
        final lastPreparation = preparation.last;

        expect(lastPreparation.isComplete, isTrue);
        expect(lastPreparation.processed, 2);
        expect(lastPreparation.failed, 1);
        expect(videoHasher.hashedPaths, <String>[failed.path, ready.path]);
        expect(hashes.store[ready.id]?.fingerprint, startsWith('video_'));

        final batch = await repository.findImageMatches(
          sources: <ImageLookupSource>[
            ImageLookupSource(
              path: '/query.mov',
              name: 'query.mov',
              size: 5000,
              lastModified: DateTime(2024),
              mediaType: MediaType.video,
            ),
          ],
          sensitivity: DuplicateSensitivity.strict,
        );

        expect(batch.searchedLibraryImages, 1);
        expect(
          batch.results.single.matches.map((match) => match.candidate.id),
          <String>[ready.id],
        );
        expect(videoHasher.hashedPaths, <String>[
          failed.path,
          ready.path,
          '/query.mov',
        ]);
      },
    );
  });

  group('DuplicateRepositoryImpl video from frame lookup', () {
    test(
      'reports coverage only for complete current five-frame sets',
      () async {
        final ready = buildMedia('ready-video', type: MediaType.video);
        final stale = buildMedia('stale-video', type: MediaType.video);
        final image = buildMedia('image');
        final frames = _FakeVideoFrameHashDataSource(
          <String, List<VideoFrameHash>>{
            ready.id: frameHashesFor(ready, <int>[0, 1, 2, 3, 4]),
            stale.id: frameHashesFor(stale, <int>[
              0,
              1,
              2,
              3,
              4,
            ], fingerprint: 'stale'),
          },
        );
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[
            ready,
            stale,
            image,
          ]),
          hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{}),
          dismissedDataSource: _FakeDismissedDataSource(),
          videoFrameHashDataSource: frames,
        );

        final coverage = await repository.getVideoFrameIndexCoverage();

        expect(coverage.totalVideos, 2);
        expect(coverage.readyVideos, 1);
        expect(coverage.pendingVideos, 1);
      },
    );

    test(
      'preparation reuses current videos and atomically stores new sets',
      () async {
        final ready = buildMedia('ready-video', type: MediaType.video);
        final pending = buildMedia('pending-video', type: MediaType.video);
        final generated = frameHashesFor(pending, <int>[10, 20, 30, 40, 50]);
        final dataSource = _FakeVideoFrameHashDataSource(
          <String, List<VideoFrameHash>>{
            ready.id: frameHashesFor(ready, <int>[0, 1, 2, 3, 4]),
          },
        );
        final hasher = _FakeVideoFrameHasher(<String, List<VideoFrameHash>?>{
          pending.path: generated,
        });
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[ready, pending]),
          hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{}),
          dismissedDataSource: _FakeDismissedDataSource(),
          videoFrameHashDataSource: dataSource,
          videoFrameHasher: hasher,
        );

        final events = await repository.hashVideoFrames().toList();

        expect(events.last.isComplete, isTrue);
        expect(events.last.reused, 1);
        expect(hasher.hashedPaths, <String>[pending.path]);
        expect(dataSource.store[pending.id], generated);
      },
    );

    test(
      'standard preparation suppresses retries until explicit retry or source change',
      () async {
        final video = buildMedia('standard-failed', type: MediaType.video);
        final root = await Directory.systemTemp.createTemp(
          'standard-diagnostics-',
        );
        addTearDown(() async {
          if (await root.exists()) {
            await root.delete(recursive: true);
          }
        });
        final frameStore = _FakeVideoFrameHashDataSource(
          <String, List<VideoFrameHash>>{},
        );
        final hasher = _FakeVideoFrameHasher(<String, List<VideoFrameHash>?>{
          video.path: null,
        });
        PreparationFailureStore newStore() =>
            PreparationFailureStore(rootDirectory: root);

        Future<List<DuplicateScanProgress>> prepare(
          MediaEntity currentVideo, {
          bool retryFailed = false,
        }) {
          return DuplicateRepositoryImpl(
            mediaRepository: _FakeMediaRepository(<MediaEntity>[currentVideo]),
            hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{}),
            dismissedDataSource: _FakeDismissedDataSource(),
            videoFrameHashDataSource: frameStore,
            videoFrameHasher: hasher,
            preparationFailureStore: newStore(),
          ).hashVideoFrames(retryFailed: retryFailed).toList();
        }

        final first = await prepare(video);
        expect(first.last.failed, 1);
        expect(hasher.hashedPaths, <String>[video.path]);

        final suppressed = await prepare(video);
        expect(suppressed.last.excludedFailureCount, 1);
        expect(hasher.hashedPaths, <String>[video.path]);

        hasher.results[video.path] = frameHashesFor(video, <int>[
          1,
          2,
          3,
          4,
          5,
        ]);
        final retried = await prepare(video, retryFailed: true);
        expect(retried.last.failed, 0);
        expect(hasher.hashedPaths, <String>[video.path, video.path]);

        hasher.results[video.path] = null;
        final changedVideo = video.copyWith(size: video.size + 1);
        final changed = await prepare(changedVideo);
        expect(changed.last.failed, 1);
        expect(hasher.hashedPaths, <String>[
          video.path,
          video.path,
          video.path,
        ]);
        final changedSuppressed = await prepare(changedVideo);
        expect(changedSuppressed.last.excludedFailureCount, 1);
        expect(hasher.hashedPaths, <String>[
          video.path,
          video.path,
          video.path,
        ]);

        final changedAgainVideo = changedVideo.copyWith(
          size: changedVideo.size + 1,
        );
        final changedAgain = await prepare(changedAgainVideo);
        expect(changedAgain.last.failed, 1);
        expect(changedAgain.last.excludedFailureCount, 0);
        expect(hasher.hashedPaths, <String>[
          video.path,
          video.path,
          video.path,
          video.path,
        ]);
      },
    );

    test(
      'does not save a queued standard failure after cancellation',
      () async {
        final video = buildMedia(
          'queued-standard-cancel',
          type: MediaType.video,
        );
        final root = await Directory.systemTemp.createTemp(
          'queued-standard-cancel-',
        );
        addTearDown(() async {
          if (await root.exists()) {
            await root.delete(recursive: true);
          }
        });
        final prior = VideoPreparationFailure.fromError(
          video: video,
          pipeline: VideoPreparationPipeline.standard,
          stage: VideoPreparationStage.decoding,
          sourceFingerprint: videoFrameLookupFingerprint(
            size: video.size,
            lastModified: video.lastModified,
          ),
          error: const VideoPreparationException(message: 'prior failure'),
        );
        final diagnosticsRoot = Directory('${root.path}/preparation_failures');
        final seed = PreparationFailureStore(rootDirectory: diagnosticsRoot);
        await seed.saveFailure(profileId: 'default', failure: prior);
        final directoryReady = Completer<Directory>();
        final saveStarted = Completer<void>();
        var resolverCalls = 0;
        final failureStore = PreparationFailureStore(
          directoryResolver: () {
            resolverCalls++;
            if (resolverCalls == 2) {
              saveStarted.complete();
              return directoryReady.future;
            }
            return Future<Directory>.value(root);
          },
        );
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[video]),
          hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{}),
          dismissedDataSource: _FakeDismissedDataSource(),
          videoFrameHashDataSource: _FakeVideoFrameHashDataSource({}),
          videoFrameHasher: _FakeVideoFrameHasher(
            <String, List<VideoFrameHash>?>{video.path: null},
          ),
          preparationFailureStore: failureStore,
        );
        final cancellation = DuplicateScanCancellation();
        final eventsFuture = repository
            .hashVideoFrames(retryFailed: true, cancellation: cancellation)
            .toList();

        await saveStarted.future;
        cancellation.cancel();
        directoryReady.complete(root);
        final events = await eventsFuture;

        expect(events.last.isCancelled, isTrue);
        expect(
          (await failureStore.getFailure(
            profileId: 'default',
            mediaId: video.id,
            pipeline: VideoPreparationPipeline.standard,
          ))!.attemptedAt,
          prior.attemptedAt,
        );
      },
    );

    test(
      'does not save a queued standard failure after supersession',
      () async {
        final video = buildMedia(
          'queued-standard-stale',
          type: MediaType.video,
        );
        final root = await Directory.systemTemp.createTemp(
          'queued-standard-stale-',
        );
        addTearDown(() async {
          if (await root.exists()) {
            await root.delete(recursive: true);
          }
        });
        final prior = VideoPreparationFailure.fromError(
          video: video,
          pipeline: VideoPreparationPipeline.standard,
          stage: VideoPreparationStage.decoding,
          sourceFingerprint: videoFrameLookupFingerprint(
            size: video.size,
            lastModified: video.lastModified,
          ),
          error: const VideoPreparationException(message: 'prior failure'),
        );
        final diagnosticsRoot = Directory('${root.path}/preparation_failures');
        final seed = PreparationFailureStore(rootDirectory: diagnosticsRoot);
        await seed.saveFailure(profileId: 'default', failure: prior);
        final directoryReady = Completer<Directory>();
        final saveStarted = Completer<void>();
        var resolverCalls = 0;
        final failureStore = PreparationFailureStore(
          directoryResolver: () {
            resolverCalls++;
            if (resolverCalls == 2) {
              saveStarted.complete();
              return directoryReady.future;
            }
            return Future<Directory>.value(root);
          },
        );
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[video]),
          hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{}),
          dismissedDataSource: _FakeDismissedDataSource(),
          videoFrameHashDataSource: _FakeVideoFrameHashDataSource({}),
          videoFrameHasher: _FakeVideoFrameHasher(
            <String, List<VideoFrameHash>?>{video.path: null},
          ),
          preparationFailureStore: failureStore,
        );
        final firstEventsFuture = repository
            .hashVideoFrames(retryFailed: true)
            .toList();

        await saveStarted.future;
        final supersedingCancellation = DuplicateScanCancellation()..cancel();
        final supersedingEventsFuture = repository
            .hashVideoFrames(cancellation: supersedingCancellation)
            .toList();
        directoryReady.complete(root);
        final firstEvents = await firstEventsFuture;
        final supersedingEvents = await supersedingEventsFuture;

        expect(firstEvents.where((event) => event.isComplete), isEmpty);
        expect(supersedingEvents.last.isCancelled, isTrue);
        expect(
          (await failureStore.getFailure(
            profileId: 'default',
            mediaId: video.id,
            pipeline: VideoPreparationPipeline.standard,
          ))!.attemptedAt,
          prior.attemptedAt,
        );
      },
    );

    test(
      'reports cancellation when a standard batch write rejects after cancellation',
      () async {
        final videos = List.generate(
          64,
          (index) => buildMedia('standard-batch-$index', type: MediaType.video),
        );
        final dataSource = _BlockingRejectingVideoFrameHashDataSource({});
        final hasher = _FakeVideoFrameHasher({
          for (var index = 0; index < videos.length; index++)
            videos[index].path: frameHashesFor(videos[index], <int>[
              index,
              index + 1,
              index + 2,
              index + 3,
              index + 4,
            ]),
        });
        final root = await Directory.systemTemp.createTemp(
          'cancelled-standard-batch-',
        );
        addTearDown(() async {
          if (await root.exists()) {
            await root.delete(recursive: true);
          }
        });
        final failureStore = PreparationFailureStore(rootDirectory: root);
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(videos),
          hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{}),
          dismissedDataSource: _FakeDismissedDataSource(),
          videoFrameHashDataSource: dataSource,
          videoFrameHasher: hasher,
          preparationFailureStore: failureStore,
        );
        final cancellation = DuplicateScanCancellation();
        final events = <DuplicateScanProgress>[];
        final done = Completer<void>();
        final subscription = repository
            .hashVideoFrames(cancellation: cancellation)
            .listen(
              events.add,
              onError: (Object error, StackTrace stackTrace) {
                if (!done.isCompleted) {
                  done.completeError(error, stackTrace);
                }
              },
              onDone: () {
                if (!done.isCompleted) {
                  done.complete();
                }
              },
            );

        await dataSource.writeStarted.future;
        expect(events.last.stage, VideoPreparationStage.chunkPersistence);
        expect(events.last.currentVideoId, videos.last.id);
        expect(events.last.currentVideoPath, videos.last.path);
        expect(events.last.isComplete, isFalse);

        cancellation.cancel();
        dataSource.rejectWrite.complete();
        await done.future;
        await subscription.cancel();

        expect(events.last.isCancelled, isTrue);
        expect(events.last.outcome, isA<VideoPreparationCancelled>());
        expect(await failureStore.getFailures(profileId: 'default'), isEmpty);
      },
    );

    test(
      'reports cancellation when a standard final write rejects after cancellation',
      () async {
        final video = buildMedia('standard-final', type: MediaType.video);
        final dataSource = _BlockingRejectingVideoFrameHashDataSource({});
        final hasher = _FakeVideoFrameHasher(<String, List<VideoFrameHash>?>{
          video.path: frameHashesFor(video, <int>[1, 2, 3, 4, 5]),
        });
        final root = await Directory.systemTemp.createTemp(
          'cancelled-standard-final-',
        );
        addTearDown(() async {
          if (await root.exists()) {
            await root.delete(recursive: true);
          }
        });
        final failureStore = PreparationFailureStore(rootDirectory: root);
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[video]),
          hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{}),
          dismissedDataSource: _FakeDismissedDataSource(),
          videoFrameHashDataSource: dataSource,
          videoFrameHasher: hasher,
          preparationFailureStore: failureStore,
        );
        final cancellation = DuplicateScanCancellation();
        final events = <DuplicateScanProgress>[];
        final done = Completer<void>();
        final subscription = repository
            .hashVideoFrames(cancellation: cancellation)
            .listen(
              events.add,
              onError: (Object error, StackTrace stackTrace) {
                if (!done.isCompleted) {
                  done.completeError(error, stackTrace);
                }
              },
              onDone: () {
                if (!done.isCompleted) {
                  done.complete();
                }
              },
            );

        await dataSource.writeStarted.future;
        expect(events.last.stage, VideoPreparationStage.chunkPersistence);
        expect(events.last.currentVideoId, video.id);
        expect(events.last.currentVideoPath, video.path);
        expect(events.last.isComplete, isFalse);

        cancellation.cancel();
        dataSource.rejectWrite.complete();
        await done.future;
        await subscription.cancel();

        expect(events.last.isCancelled, isTrue);
        expect(events.last.outcome, isA<VideoPreparationCancelled>());
        expect(await failureStore.getFailures(profileId: 'default'), isEmpty);
      },
    );

    test(
      'does not complete after a successful standard final write is cancelled',
      () async {
        final video = buildMedia(
          'successful-standard-final',
          type: MediaType.video,
        );
        final dataSource = _BlockingSuccessfulVideoFrameHashDataSource({});
        final hasher = _FakeVideoFrameHasher(<String, List<VideoFrameHash>?>{
          video.path: frameHashesFor(video, <int>[1, 2, 3, 4, 5]),
        });
        final root = await Directory.systemTemp.createTemp(
          'cancelled-successful-standard-final-',
        );
        addTearDown(() async {
          if (await root.exists()) {
            await root.delete(recursive: true);
          }
        });
        final failureStore = PreparationFailureStore(rootDirectory: root);
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[video]),
          hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{}),
          dismissedDataSource: _FakeDismissedDataSource(),
          videoFrameHashDataSource: dataSource,
          videoFrameHasher: hasher,
          preparationFailureStore: failureStore,
        );
        final cancellation = DuplicateScanCancellation();
        final events = <DuplicateScanProgress>[];
        final done = Completer<void>();
        final subscription = repository
            .hashVideoFrames(cancellation: cancellation)
            .listen(
              events.add,
              onError: (Object error, StackTrace stackTrace) {
                if (!done.isCompleted) {
                  done.completeError(error, stackTrace);
                }
              },
              onDone: () {
                if (!done.isCompleted) {
                  done.complete();
                }
              },
            );

        await dataSource.writeStarted.future;
        expect(events.last.stage, VideoPreparationStage.chunkPersistence);
        expect(events.last.currentVideoId, video.id);
        expect(events.last.isComplete, isFalse);

        cancellation.cancel();
        dataSource.completeWrite.complete();
        await done.future;
        await subscription.cancel();

        expect(events.last.isCancelled, isTrue);
        expect(events.last.isComplete, isFalse);
        expect(events.where((event) => event.isComplete), isEmpty);
        expect(await failureStore.getFailures(profileId: 'default'), isEmpty);
      },
    );

    test(
      'does not complete an exact batch after cancellation during final validation',
      () async {
        final videos = List.generate(
          64,
          (index) => buildMedia(
            'final-validation-cancel-$index',
            type: MediaType.video,
          ),
        );
        final dataSource = _FakeVideoFrameHashDataSource({});
        final hasher = _FakeVideoFrameHasher({
          for (var index = 0; index < videos.length; index++)
            videos[index].path: frameHashesFor(videos[index], <int>[
              index,
              index + 1,
              index + 2,
              index + 3,
              index + 4,
            ]),
        });
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(videos),
          hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{}),
          dismissedDataSource: _FakeDismissedDataSource(),
          videoFrameHashDataSource: dataSource,
          videoFrameHasher: hasher,
        );
        final cancellation = DuplicateScanCancellation();
        final events = <DuplicateScanProgress>[];
        final done = Completer<void>();
        final subscription = repository
            .hashVideoFrames(cancellation: cancellation)
            .listen(
              (event) {
                events.add(event);
                if (event.stage == VideoPreparationStage.finalValidation &&
                    event.currentVideoId == videos.last.id) {
                  cancellation.cancel();
                }
              },
              onError: (Object error, StackTrace stackTrace) {
                if (!done.isCompleted) {
                  done.completeError(error, stackTrace);
                }
              },
              onDone: () {
                if (!done.isCompleted) {
                  done.complete();
                }
              },
            );
        await done.future;
        await subscription.cancel();

        expect(events.last.isCancelled, isTrue);
        expect(events.where((event) => event.isComplete), isEmpty);
      },
    );

    test(
      'does not complete an exact batch superseded during final validation',
      () async {
        final videos = List.generate(
          64,
          (index) => buildMedia(
            'final-validation-stale-$index',
            type: MediaType.video,
          ),
        );
        final dataSource = _FakeVideoFrameHashDataSource({});
        final hasher = _FakeVideoFrameHasher({
          for (var index = 0; index < videos.length; index++)
            videos[index].path: frameHashesFor(videos[index], <int>[
              index,
              index + 1,
              index + 2,
              index + 3,
              index + 4,
            ]),
        });
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(videos),
          hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{}),
          dismissedDataSource: _FakeDismissedDataSource(),
          videoFrameHashDataSource: dataSource,
          videoFrameHasher: hasher,
        );
        final firstEvents = <DuplicateScanProgress>[];
        final firstDone = Completer<void>();
        late Future<List<DuplicateScanProgress>> secondResult;
        final firstSubscription = repository.hashVideoFrames().listen(
          (event) {
            firstEvents.add(event);
            if (event.stage == VideoPreparationStage.finalValidation &&
                event.currentVideoId == videos.last.id) {
              final cancellation = DuplicateScanCancellation()..cancel();
              secondResult = repository
                  .hashVideoFrames(cancellation: cancellation)
                  .toList();
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!firstDone.isCompleted) {
              firstDone.completeError(error, stackTrace);
            }
          },
          onDone: () {
            if (!firstDone.isCompleted) {
              firstDone.complete();
            }
          },
        );

        await firstDone.future;
        await firstSubscription.cancel();
        final secondEvents = await secondResult;

        expect(firstEvents.where((event) => event.isComplete), isEmpty);
        expect(secondEvents.last.isCancelled, isTrue);
      },
    );

    test(
      'does not complete a stale standard final write after a newer operation',
      () async {
        final video = buildMedia('stale-standard-final', type: MediaType.video);
        final dataSource = _BlockingSuccessfulVideoFrameHashDataSource({});
        final hasher = _FakeVideoFrameHasher(<String, List<VideoFrameHash>?>{
          video.path: frameHashesFor(video, <int>[1, 2, 3, 4, 5]),
        });
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[video]),
          hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{}),
          dismissedDataSource: _FakeDismissedDataSource(),
          videoFrameHashDataSource: dataSource,
          videoFrameHasher: hasher,
        );
        final firstEvents = <DuplicateScanProgress>[];
        final firstDone = Completer<void>();
        final firstSubscription = repository.hashVideoFrames().listen(
          firstEvents.add,
          onError: (Object error, StackTrace stackTrace) {
            if (!firstDone.isCompleted) {
              firstDone.completeError(error, stackTrace);
            }
          },
          onDone: () {
            if (!firstDone.isCompleted) {
              firstDone.complete();
            }
          },
        );

        await dataSource.writeStarted.future;
        final secondCancellation = DuplicateScanCancellation()..cancel();
        final secondEvents = await repository
            .hashVideoFrames(cancellation: secondCancellation)
            .toList();
        dataSource.completeWrite.complete();
        await firstDone.future;
        await firstSubscription.cancel();

        expect(firstEvents.where((event) => event.isComplete), isEmpty);
        expect(firstEvents.last.isCancelled, isFalse);
        expect(secondEvents.last.isCancelled, isTrue);
      },
    );

    test(
      'continues after one frame preparation fails and searches current frames',
      () async {
        final failed = buildMedia('failed-video', type: MediaType.video);
        final ready = buildMedia('ready-video', type: MediaType.video);
        final generated = frameHashesFor(ready, <int>[0, 1, 2, 3, 4]);
        final stale = frameHashesFor(failed, <int>[
          0,
          1,
          2,
          3,
          4,
        ], fingerprint: 'stale');
        final dataSource = _FakeVideoFrameHashDataSource(
          <String, List<VideoFrameHash>>{failed.id: stale},
        );
        final hasher = _FakeVideoFrameHasher(<String, List<VideoFrameHash>?>{
          failed.path: null,
          ready.path: generated,
        });
        final queryHasher = _FakeHasher(<String, ImageHashResult?>{
          '/frame.jpg': const ImageHashResult(hash: 0, width: 800, height: 600),
        });
        final repository = DuplicateRepositoryImpl(
          mediaRepository: _FakeMediaRepository(<MediaEntity>[failed, ready]),
          hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{}),
          dismissedDataSource: _FakeDismissedDataSource(),
          videoFrameHashDataSource: dataSource,
          videoFrameHasher: hasher,
          hasher: queryHasher,
        );

        final preparation = await repository.hashVideoFrames().toList();
        final lastPreparation = preparation.last;

        expect(lastPreparation.isComplete, isTrue);
        expect(lastPreparation.processed, 2);
        expect(lastPreparation.failed, 1);
        expect(hasher.hashedPaths, <String>[failed.path, ready.path]);
        expect(dataSource.store[failed.id], stale);
        expect(dataSource.store[ready.id], generated);

        ImageLookupVerificationSummary? lastUpdateSummary;
        final batch = await repository.findImageMatches(
          sources: <ImageLookupSource>[
            ImageLookupSource(
              path: '/frame.jpg',
              name: 'frame.jpg',
              size: 100,
              lastModified: DateTime(2024),
            ),
          ],
          sensitivity: DuplicateSensitivity.strict,
          lookupMode: MediaLookupMode.videoFromFrame,
          onUpdate: (update) {
            lastUpdateSummary = update.verificationSummary;
          },
        );

        expect(batch.searchedLibraryImages, 1);
        expect(
          batch.results.single.matches.map((match) => match.candidate.id),
          <String>[ready.id],
        );
        expect(lastUpdateSummary?.eligibleVideoCount, 1);
        expect(lastUpdateSummary?.verifiedVideoCount, 1);
      },
    );

    test('returns each video once using its closest sampled frame', () async {
      final first = buildMedia('first-video', type: MediaType.video);
      final second = buildMedia('second-video', type: MediaType.video);
      final image = buildMedia('identical-image');
      final frameDataSource = _FakeVideoFrameHashDataSource(
        <String, List<VideoFrameHash>>{
          first.id: frameHashesFor(first, <int>[0xFF, 3, 0xFF, 0xFF, 0xFF]),
          second.id: frameHashesFor(second, <int>[0xFF, 0xFF, 7, 0xFF, 0xFF]),
        },
      );
      final queryHasher = _FakeHasher(<String, ImageHashResult?>{
        '/frame.jpg': const ImageHashResult(hash: 0, width: 800, height: 600),
      });
      final repository = DuplicateRepositoryImpl(
        mediaRepository: _FakeMediaRepository(<MediaEntity>[
          first,
          second,
          image,
        ]),
        hashDataSource: _FakeHashDataSource(<String, PerceptualHash>{
          image.id: hashFor(image, 0),
        }),
        dismissedDataSource: _FakeDismissedDataSource(),
        videoFrameHashDataSource: frameDataSource,
        hasher: queryHasher,
      );
      final source = ImageLookupSource(
        path: '/frame.jpg',
        name: 'frame.jpg',
        size: 100,
        lastModified: DateTime(2024),
      );

      final batch = await repository.findImageMatches(
        sources: <ImageLookupSource>[source],
        sensitivity: DuplicateSensitivity.strict,
        lookupMode: MediaLookupMode.videoFromFrame,
      );

      final matches = batch.results.single.matches;
      expect(matches.map((match) => match.candidate.id), <String>[
        first.id,
        second.id,
      ]);
      expect(matches.map((match) => match.distance), <int>[2, 3]);
      expect(matches.first.matchedVideoFrame?.positionPercent, 30);
      expect(
        matches.first.matchedVideoFrame?.timestamp,
        const Duration(seconds: 20),
      );
      expect(batch.searchedLibraryImages, 2);
    });
  });
}
